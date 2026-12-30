#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <dlfcn.h>
#import <poll.h>
#import <unistd.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
static int rescue(NSArray<NSString *> *ids) {
 void *h=dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY);
 typedef CGError (*Fn)(CGDisplayConfigRef,CGDirectDisplayID,bool);
 Fn fn=h?(Fn)dlsym(h,"SLSConfigureDisplayEnabled"):NULL;if(!fn)return 2;
 CGDisplayConfigRef c=NULL;if(CGBeginDisplayConfiguration(&c))return 3;
 for(NSString *v in ids)if(fn(c,(uint32_t)v.intValue,true)){CGCancelDisplayConfiguration(c);return 4;}
 return CGCompleteDisplayConfiguration(c,kCGConfigureForSession);
}
static int watchdog(NSArray<NSString *> *ids) {
 write(STDOUT_FILENO,"R",1);
 struct pollfd p={.fd=STDIN_FILENO,.events=POLLIN};char b;
 while(poll(&p,1,6000)>0){if(read(STDIN_FILENO,&b,1)!=1)break;if(b=='Q')return 0;}
 for(int i=0;i<30;i++){if(rescue(ids)==0)return 0;sleep(1);}return 5;
}
@interface NSObject (Virtual)
- (id)initWithDescriptor:(id)d;
- (id)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
- (BOOL)applySettings:(id)s;
- (unsigned int)displayID;
- (void)setDispatchQueue:(dispatch_queue_t)q;
@end
@interface App : NSObject <NSApplicationDelegate>
@property NSStatusItem *item;
@property id display;
@property IOPMAssertionID assertion;
@property NSMutableArray<NSNumber *> *disabled;
@property CGDirectDisplayID previousMain;
@property NSTimer *recovery;
@property EventHotKeyRef hotkey;
@property NSTask *guard;
@property NSPipe *guardPipe;
@property NSTimer *heartbeat;
@property BOOL longMode;
@property NSTimeInterval restoreStarted;
@property NSUInteger restoreAttempts;
@property NSString *lastTiming;
@property NSPanel *reminder;
@property BOOL suppressReminder;
- (void)hotkeyRestore;
- (void)restore;
- (void)closeReminder;
@end
static OSStatus restoreKey(EventHandlerCallRef next, EventRef event, void *context) { [(App *)(__bridge id)context hotkeyRestore]; return noErr; }
@interface App ()
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
 self.item=[[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
 self.disabled=[NSMutableArray new];
 EventHotKeyID key={.signature='VSBa',.id=1};
 EventTypeSpec type={kEventClassKeyboard,kEventHotKeyPressed};
 InstallApplicationEventHandler(restoreKey,1,&type,(__bridge void *)self,NULL);
 EventHotKeyRef ref=NULL;
 if(RegisterEventHotKey(kVK_ANSI_R,cmdKey|optionKey|controlKey,key,GetApplicationEventTarget(),0,&ref)==noErr)self.hotkey=ref;
 NSNotificationCenter *ws=[NSWorkspace sharedWorkspace].notificationCenter;
 [ws addObserver:self selector:@selector(sessionWillLeave:) name:NSWorkspaceSessionDidResignActiveNotification object:nil];
 [ws addObserver:self selector:@selector(sessionWillLeave:) name:NSWorkspaceWillPowerOffNotification object:nil];
 self.item.button.title=@"▣"; [self menu];
 if(![[NSUserDefaults standardUserDefaults] boolForKey:@"welcomeShown"]){[self welcome];[[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"welcomeShown"];}

}
- (void)menu {
 NSString *symbol=self.disabled.count?@"display.trianglebadge.exclamationmark":(self.display?@"display.2":@"display");
 NSString *state=self.disabled.count?@"远程模式：物理屏已关闭":(self.display?@"虚拟屏已开启":@"虚拟屏已关闭");
 NSImage *icon=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:state];
 self.item.button.image=icon;self.item.button.imagePosition=NSImageLeft;
 self.item.button.title=self.disabled.count?@" 远程":(self.display?@" 开":@" 关");
 self.item.button.toolTip=[state stringByAppendingString:@" · 恢复快捷键 ⌃⌥⌘R"];
 self.item.button.accessibilityLabel=state;
 NSMenu *m=[NSMenu new];
 NSArray *titles=@[self.display?@"关闭虚拟屏":@"开启虚拟屏 · 2560×1440",self.assertion?@"关闭防休眠":@"开启防休眠",@"进入远程模式 · 持续关闭物理屏",@"恢复物理屏并关闭虚拟屏",@"仅恢复物理屏 · ⌃⌥⌘R",@"关闭物理屏 · 15 秒自动恢复测试",@"使用指南",@"关于 VirtualScreenBar",@"退出"];
 NSArray *actions=@[NSStringFromSelector(@selector(toggle)),NSStringFromSelector(@selector(awake)),NSStringFromSelector(@selector(persistent)),NSStringFromSelector(@selector(restoreAndClose)),NSStringFromSelector(@selector(restore)),NSStringFromSelector(@selector(remote)),NSStringFromSelector(@selector(welcome)),NSStringFromSelector(@selector(about)),NSStringFromSelector(@selector(quit))];
 for(NSUInteger i=0;i<titles.count;i++){NSMenuItem *v=[[NSMenuItem alloc]initWithTitle:titles[i] action:NSSelectorFromString(actions[i]) keyEquivalent:@""];v.target=self;[m addItem:v];}NSMenuItem *timing=[[NSMenuItem alloc] initWithTitle:self.lastTiming?:@"恢复耗时：暂无记录" action:@selector(showTiming) keyEquivalent:@""];timing.target=self;[m insertItem:timing atIndex:m.numberOfItems-1];self.item.menu=m;
}
- (void)alert:(NSString *)s {NSAlert *a=[NSAlert new];a.messageText=s;[a runModal];}
- (void)toggle {
 if(self.display){if(self.disabled.count){self.suppressReminder=YES;[self restore];self.suppressReminder=NO;if(self.disabled.count)return;}[self closeReminder];self.display=nil;[self menu];return;}
 @try {
 Class dc=NSClassFromString(@"CGVirtualDisplayDescriptor"),vc=NSClassFromString(@"CGVirtualDisplay"),sc=NSClassFromString(@"CGVirtualDisplaySettings"),mc=NSClassFromString(@"CGVirtualDisplayMode");
 if(!dc||!vc||!sc||!mc){[self alert:@"当前系统不提供虚拟显示器接口"];return;}
 id d=[dc new];[d setValue:@"VirtualScreenBar" forKey:@"name"];[d setValue:@2560 forKey:@"maxPixelsWide"];[d setValue:@1440 forKey:@"maxPixelsHigh"];[d setValue:[NSValue valueWithSize:NSMakeSize(600,340)] forKey:@"sizeInMillimeters"];[d setValue:@505 forKey:@"vendorID"];[d setValue:@80 forKey:@"productID"];[d setValue:@20261229 forKey:@"serialNum"];[d setDispatchQueue:dispatch_get_main_queue()];
 id v=[[vc alloc]initWithDescriptor:d];id s=[sc new];[s setValue:@0 forKey:@"hiDPI"];[s setValue:@[[[mc alloc]initWithWidth:2560 height:1440 refreshRate:60]] forKey:@"modes"];
 if(!v||![v applySettings:s]){[self alert:@"虚拟屏创建失败，物理屏保持不变"];return;}self.display=v;
 }@catch(NSException *e){[self alert:[@"系统接口不兼容：" stringByAppendingString:e.reason]];}[self menu];
}
- (void)awake {if(self.disabled.count && self.assertion){[self alert:@"远程模式期间请保持防休眠；先恢复物理屏再关闭"];return;}if(self.assertion){IOPMAssertionRelease(self.assertion);self.assertion=0;}else{IOPMAssertionID aid=0;IOReturn r=IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep,kIOPMAssertionLevelOn,CFSTR("VirtualScreenBar remote session"),&aid);if(r==kIOReturnSuccess)self.assertion=aid;else [self alert:@"无法开启防休眠"];}[self menu];}
- (CGError)setDisplays:(BOOL)enabled {
 void *h=dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",RTLD_LAZY);
 typedef CGError (*Enable)(CGDisplayConfigRef,CGDirectDisplayID,bool);
 Enable fn=h?(Enable)dlsym(h,"SLSConfigureDisplayEnabled"):NULL;
 if(!fn)return kCGErrorNotImplemented;
 CGDisplayConfigRef c=NULL;CGError e=CGBeginDisplayConfiguration(&c);if(e)return e;
 for(NSNumber *n in self.disabled){e=fn(c,n.unsignedIntValue,enabled);if(e){CGCancelDisplayConfiguration(c);return e;}}
 return CGCompleteDisplayConfiguration(c,kCGConfigureForSession);
}
- (void)persistent {
 if(![[NSUserDefaults standardUserDefaults] boolForKey:@"continuousWarningAccepted"]){NSAlert *a=[NSAlert new];a.messageText=@"先完成 15 秒关屏与快捷键恢复测试";a.informativeText=@"不同 Mac 和显示器可能不兼容。请确认本机已经完成测试；持续模式需用 ⌃⌥⌘R 或菜单恢复。首次测试请人在电脑前。";[a addButtonWithTitle:@"返回先测试"];[a addButtonWithTitle:@"本机已测试，继续"];if([a runModal]!=NSAlertSecondButtonReturn)return;[[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"continuousWarningAccepted"];}
 self.longMode=YES;[self remote];self.longMode=NO;}
- (BOOL)startGuard {
 self.guardPipe=[NSPipe pipe];NSPipe *ready=[NSPipe pipe];self.guard=[NSTask new];
 self.guard.executableURL=[NSURL fileURLWithPath:NSBundle.mainBundle.executablePath];
 NSMutableArray *a=[NSMutableArray arrayWithObject:@"--watchdog"];for(NSNumber *n in self.disabled)[a addObject:n.stringValue];self.guard.arguments=a;
 self.guard.standardInput=self.guardPipe;self.guard.standardOutput=ready;
 NSError *error=nil;if(![self.guard launchAndReturnError:&error])return NO;
 [self.guardPipe.fileHandleForReading closeFile];[ready.fileHandleForWriting closeFile];
 struct pollfd fd={.fd=ready.fileHandleForReading.fileDescriptor,.events=POLLIN};
 if(poll(&fd,1,2000)<=0)return NO;
 NSData *r=[ready.fileHandleForReading readDataOfLength:1];if(r.length!=1)return NO;
 self.heartbeat=[NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(beat) userInfo:nil repeats:YES];[[NSRunLoop mainRunLoop] addTimer:self.heartbeat forMode:NSRunLoopCommonModes];return YES;
}
- (void)beat {@try{[self.guardPipe.fileHandleForWriting writeData:[@"H" dataUsingEncoding:NSUTF8StringEncoding]];}@catch(NSException *e){[self restore];}}
- (void)remote {
 if(self.disabled.count){[self alert:@"请先恢复物理屏"];return;}
 if(!self.hotkey){[self alert:@"恢复快捷键注册失败，不能关闭物理屏"];return;}
 if(!self.display)[self toggle];
 if(!self.display || !CGDisplayIsActive([self.display displayID])){[self alert:@"虚拟屏尚未就绪，请稍后再试"];return;}
 if(CGMainDisplayID()!=[self.display displayID]){[self alert:@"请先在系统设置中把虚拟屏设为主显示器，再进行测试"];return;}
 uint32_t count=0;CGDirectDisplayID ids[32];
 if(CGGetOnlineDisplayList(32,ids,&count)!=kCGErrorSuccess)return;
 for(uint32_t i=0;i<count;i++)if(ids[i]!=[self.display displayID] && CGDisplayVendorNumber(ids[i])!=505)[self.disabled addObject:@(ids[i])];
 if(!self.disabled.count){[self alert:@"没有可关闭的物理屏，请先打开显示器"];return;}
 self.previousMain=self.disabled.firstObject.unsignedIntValue;
 if(!self.assertion)[self awake];
 if(!self.assertion){[self.disabled removeAllObjects];return;}
 if(![self startGuard]){[self.guardPipe.fileHandleForWriting closeFile];[self.disabled removeAllObjects];[self alert:@"独立恢复进程未就绪，取消断屏"];return;}
 // Schedule recovery before touching the display configuration.
 if(!self.longMode)self.recovery=[NSTimer scheduledTimerWithTimeInterval:15 target:self selector:@selector(restore) userInfo:nil repeats:NO];
 CGError e=[self setDisplays:NO];
 if(e){[self restore];[self alert:[NSString stringWithFormat:@"断屏接口失败（%d），已尝试恢复",e]];}
 [self menu];
}
- (NSString *)timingPath {return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/VirtualScreenBar/restore.log"];}
- (void)logTiming:(NSString *)message {
 NSString *path=[self timingPath];[[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
 NSString *line=[NSString stringWithFormat:@"%@ %@\n",[NSDate date],message];
 if(![[NSFileManager defaultManager] fileExistsAtPath:path])[[NSData data] writeToFile:path atomically:YES];
 NSFileHandle *f=[NSFileHandle fileHandleForWritingAtPath:path];[f seekToEndOfFile];[f writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];[f closeFile];
}
- (void)showTiming {[self alert:[NSString stringWithFormat:@"%@\n日志：%@\n系统上线不代表面板已经亮起。",self.lastTiming?:@"暂无记录",[self timingPath]]];}
- (void)closeReminder {if(self.reminder){[self.reminder close];self.reminder=nil;}}
- (void)confirmCloseVirtual {[self closeReminder];[self restoreAndClose];}
- (void)showReminderForDisplays:(NSArray<NSNumber *> *)ids {
 if(!self.display || self.disabled.count || self.suppressReminder)return;
 @try {
 [self closeReminder];
 NSScreen *target=nil;
 for(NSScreen *s in NSScreen.screens){NSNumber *num=s.deviceDescription[@"NSScreenNumber"];if(num && [ids containsObject:num]){target=s;break;}}
 if(!target)target=NSScreen.mainScreen?:NSScreen.screens.firstObject;
 NSRect f=target?target.visibleFrame:NSMakeRect(0,0,1440,900);
 CGFloat w=460,h=178;
 NSRect rect=NSMakeRect(NSMidX(f)-w/2,NSMidY(f)-h/2,w,h);
 NSPanel *p=[[NSPanel alloc]initWithContentRect:rect styleMask:(NSWindowStyleMaskTitled|NSWindowStyleMaskClosable) backing:NSBackingStoreBuffered defer:NO];
 p.title=@"VirtualScreenBar · 切用户提醒";
 p.level=NSStatusWindowLevel;
 p.hidesOnDeactivate=NO;
 p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
 p.releasedWhenClosed=NO;
 NSView *cv=p.contentView;
 NSTextField *t=[NSTextField labelWithString:@"⚠️ 物理屏已恢复，但虚拟屏仍在运行"];
 t.font=[NSFont boldSystemFontOfSize:16];t.frame=NSMakeRect(24,124,w-48,26);[cv addSubview:t];
 NSTextField *d=[NSTextField wrappingLabelWithString:@"如果准备切换用户或锁屏，请先点击下方按钮关闭虚拟屏，避免登录界面黑屏或显示异常。"];
 d.font=[NSFont systemFontOfSize:13];d.textColor=[NSColor secondaryLabelColor];d.frame=NSMakeRect(24,68,w-48,46);[cv addSubview:d];
 NSButton *closeBtn=[NSButton buttonWithTitle:@"立即关闭虚拟屏（切用户前点此）" target:self action:@selector(confirmCloseVirtual)];
 closeBtn.bezelStyle=NSBezelStyleRounded;closeBtn.keyEquivalent=@"\r";closeBtn.frame=NSMakeRect(w-254,18,230,32);[cv addSubview:closeBtn];
 NSButton *keepBtn=[NSButton buttonWithTitle:@"继续保留虚拟屏" target:self action:@selector(closeReminder)];
 keepBtn.bezelStyle=NSBezelStyleRounded;keepBtn.keyEquivalent=@"\x1b";keepBtn.frame=NSMakeRect(24,18,140,32);[cv addSubview:keepBtn];
 self.reminder=p;[NSApp activateIgnoringOtherApps:YES];[p makeKeyAndOrderFront:nil];
 [self logTiming:@"已弹出切用户提醒浮窗"];
 }@catch(NSException *e){[self logTiming:[NSString stringWithFormat:@"提醒浮窗异常：%@",e.reason]];}
}
- (void)hotkeyRestore {[self logTiming:@"收到恢复快捷键"];[self restore];}
- (void)restoreAndClose {
 [self closeReminder];
 self.suppressReminder=YES;
 if(self.disabled.count)[self restore];
 self.suppressReminder=NO;
 if(self.disabled.count)return;
 if(self.display){self.display=nil;[self logTiming:@"已恢复物理屏并关闭虚拟屏"];}
 [self menu];
}
- (void)sessionWillLeave:(NSNotification *)n {
 [self closeReminder];
 if(!self.disabled.count && !self.display)return;
 [self logTiming:[NSString stringWithFormat:@"收到会话切出通知(%@)，自动清理显示配置",n.name]];
 self.suppressReminder=YES;
 if(self.disabled.count)[self restore];
 self.suppressReminder=NO;
 if(!self.disabled.count && self.display){self.display=nil;[self logTiming:@"会话切出前已自动关闭虚拟屏"];}
 [self menu];
}
- (void)restore {
 if(!self.disabled.count)return;
 [self.recovery invalidate];self.recovery=nil;
 if(!self.restoreStarted){self.restoreStarted=NSProcessInfo.processInfo.systemUptime;self.restoreAttempts=0;[self logTiming:@"开始恢复物理屏"];}
 self.restoreAttempts++;
 NSTimeInterval callStart=NSProcessInfo.processInfo.systemUptime;
 CGError e=[self setDisplays:YES];
 [self logTiming:[NSString stringWithFormat:@"恢复接口 第%lu次 返回%d 耗时%.1fms",(unsigned long)self.restoreAttempts,e,(NSProcessInfo.processInfo.systemUptime-callStart)*1000]];
 if(e){NSLog(@"恢复失败 %d，保留重试状态",e);self.recovery=[NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(restore) userInfo:nil repeats:NO];return;}
 NSArray *restored=[self.disabled copy];NSTimeInterval start=self.restoreStarted;
 self.lastTiming=[NSString stringWithFormat:@"恢复接口完成：%.0f ms · %lu 次",(NSProcessInfo.processInfo.systemUptime-start)*1000,(unsigned long)self.restoreAttempts];
 self.restoreStarted=0;
 [self.recovery invalidate];self.recovery=nil;[self.heartbeat invalidate];self.heartbeat=nil;
 @try{[self.guardPipe.fileHandleForWriting writeData:[@"Q" dataUsingEncoding:NSUTF8StringEncoding]];[self.guardPipe.fileHandleForWriting closeFile];}@catch(NSException *e){}
 self.guard=nil;self.guardPipe=nil;[self.disabled removeAllObjects];[self menu];
 [self observeRestored:restored start:start attempts:0];
}
- (void)observeRestored:(NSArray<NSNumber *> *)ids start:(NSTimeInterval)start attempts:(NSUInteger)attempts {
 BOOL online=YES;for(NSNumber *n in ids){CGDirectDisplayID did=n.unsignedIntValue;if(!CGDisplayIsOnline(did)||(!CGDisplayIsActive(did)&&CGDisplayMirrorsDisplay(did)==kCGNullDirectDisplay))online=NO;}
 if(online){double ms=(NSProcessInfo.processInfo.systemUptime-start)*1000;self.lastTiming=[NSString stringWithFormat:@"物理屏系统上线：%.0f ms",ms];[self logTiming:self.lastTiming];[self menu];dispatch_after(dispatch_time(DISPATCH_TIME_NOW,500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self showReminderForDisplays:ids];});return;}
 if(attempts>=100){[self logTiming:@"10 秒内未检测到所有物理屏上线"];self.lastTiming=@"恢复接口成功，上线检测超时";[self menu];[self showReminderForDisplays:ids];return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self observeRestored:ids start:start attempts:attempts+1];});
}
- (void)welcome {[self alert:@"欢迎使用 VirtualScreenBar\n\n1. 开启虚拟屏。\n2. 系统设置 → 显示器，将 VirtualScreenBar 设为主显示器。\n3. 从 RustDesk / Jump Desktop 连接，确认能操作虚拟桌面。\n4. 人在电脑前，先做 15 秒关闭测试，并试按 ⌃⌥⌘R 恢复。\n5. 测试通过后，再进入持续远程模式。\n\n关＝虚拟屏关闭；开＝虚拟屏开启；远程＝物理屏已关闭。恢复物理屏后会弹出切用户提醒，可一键关闭虚拟屏；切换用户或退出前也会自动尝试清理。\n\n这是预览版，使用 macOS 私有显示接口；其他机型尚未验证。若不能恢复，重新插接显示器或重新登录。手动按电源键关闭的显示器需要手动开启。"];}
- (void)about {[self alert:@"VirtualScreenBar 0.2.3 · 预览版\n虚拟桌面与远程显示控制\n\n本地处理，不上传屏幕内容；恢复诊断保存在 ~/Library/Logs/VirtualScreenBar/restore.log。\n本包为本地临时签名，未经过 Apple 公证。已验证环境：M1 Max、macOS 27.3.1、PF 272W240。其他环境需先测试。"];} 
- (void)help {[self alert:@"开启虚拟屏，并在系统设置中设为主显示器。关闭物理屏测试会自动开启防休眠，15 秒后恢复。\n\n人在电脑前可按 Control＋Option＋Command＋R，或在菜单点恢复物理屏。若用显示器电源键关屏，仍需手动开机。\n\n持续模式无自动恢复倒计时；独立恢复进程在主进程退出或心跳中断约 6 秒后尝试恢复；物理屏恢复成功前不会关闭虚拟屏或退出。接口异常或进程崩溃时仍可能需要重新插接显示器或重新登录。"];}
- (void)quit {[self closeReminder];self.suppressReminder=YES;[self restore];self.suppressReminder=NO;if(self.disabled.count){[self alert:@"物理屏尚未恢复，暂不退出，请重试恢复或重新连接显示器"];return;}self.display=nil;if(self.assertion)IOPMAssertionRelease(self.assertion);[NSApp terminate:nil];}
@end
int main(int argc,const char **argv){@autoreleasepool{if(argc>1 && strcmp(argv[1],"--watchdog")==0){NSMutableArray *ids=[NSMutableArray new];for(int i=2;i<argc;i++)[ids addObject:@(argv[i])];return watchdog(ids);}NSApplication *a=[NSApplication sharedApplication];[a setActivationPolicy:NSApplicationActivationPolicyAccessory];App *d=[App new];a.delegate=d;[a run];}return 0;}
