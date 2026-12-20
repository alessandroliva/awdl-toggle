#import <Cocoa/Cocoa.h>
#include <ifaddrs.h>
#include <net/if.h>

typedef NS_ENUM(NSInteger, LinkState) { Unknown, Down, Up };

static LinkState readLink(void) {
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list)) return Unknown;
    LinkState result = Unknown;
    for (struct ifaddrs *i = list; i; i = i->ifa_next) {
        if (!strcmp(i->ifa_name, "awdl0")) {
            result = (i->ifa_flags & IFF_UP) ? Up : Down;
            break;
        }
    }
    freeifaddrs(list);
    return result;
}

#import <Security/Authorization.h>
#include <poll.h>
#include <fcntl.h>

// Only system executables run with privileges. EOF ends the session.
// Never interpolate input into the script or pass it to ifconfig.
#define LOOP "while IFS= read -r op; do case \"$op\" in " \
 "1) /sbin/ifconfig awdl0 up ;; 0) /sbin/ifconfig awdl0 down ;; " \
 "*) exit 2 ;; esac && echo Y || echo N; done"

@interface Session : NSObject
@property FILE *channel;
@end
@implementation Session
- (void)close {
    if (_channel) fclose(_channel);
    _channel = NULL;
}
- (void)dealloc { [self close]; }
- (OSStatus)connect {
    AuthorizationRef auth = NULL;
    OSStatus status = AuthorizationCreate(NULL, NULL, 0, &auth);
    if (status) return status;
    char *args[] = {"-p", "-c", LOOP, NULL};
    // Session-scoped pipe avoids a permanently installed privileged service.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    status = AuthorizationExecuteWithPrivileges(auth, "/bin/sh", 0, args, &_channel);
#pragma clang diagnostic pop
    AuthorizationFree(auth, 0);
    if (!status && _channel) {
        fcntl(fileno(_channel), F_SETFD, FD_CLOEXEC);
    } else {
        _channel = NULL;
        if (!status) return errAuthorizationInternal;
    }
    return status;
}
- (OSStatus)apply:(LinkState)target {
    if (target != Up && target != Down) return paramErr;
    if (!_channel) {
        OSStatus status = [self connect];
        if (status) return status;
    }
    int fd = fileno(_channel);
    struct pollfd p = {fd, POLLIN, 0};
    char reply[2];
    if (write(fd, target == Up ? "1\n" : "0\n", 2) == 2 &&
        poll(&p, 1, 4000) > 0 && read(fd, reply, 2) == 2 && reply[0] == 'Y') return 0;
    [self close];
    return errAuthorizationInternal;
}
@end

#import "Latency.h"
#import "LatencyView.h"
// Draw both the steady states and the short transition at menu bar scale.
static NSImage *radioIcon(CGFloat t) {
    CGFloat waves = 1 + t*t*(3-2*t);
    CGFloat slash = MAX(0,1-3*t);
    NSImage *icon = [NSImage imageWithSize:NSMakeSize(20,18) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor set];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.35,7.35,3.3,3.3)] fill];
        for (int i=0;i<2;i++) {
            CGFloat amount = MIN(1, MAX(0,waves-i));
            if (!amount) continue;
            [[NSColor colorWithWhite:0 alpha:amount] setStroke];
            for (int side=0;side<2;side++) {
                NSBezierPath *a=[NSBezierPath bezierPath];
                [a appendBezierPathWithArcWithCenter:NSMakePoint(10,9) radius:4.7+3.4*i
                    startAngle:180*side-46 endAngle:180*side+46];
                a.lineWidth=1.65;
                a.lineCapStyle=NSLineCapStyleRound;
                [a stroke];
            }
        }
        if (slash>0) {
            NSBezierPath *line=[NSBezierPath bezierPath];
            [line moveToPoint:NSMakePoint(3,16)];
            [line lineToPoint:NSMakePoint(17,2)];
            line.lineCapStyle=NSLineCapStyleRound;
            line.lineWidth=1.7;
            [[NSColor colorWithWhite:0 alpha:slash] setStroke];
            [line stroke];
        }
        return YES;
    }];
    icon.template=YES;
    return icon;
}

@interface Controller : NSObject <NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate>
@property(strong) NSWindow *window;
@property(strong) LatencyView *chart;
@property(strong) NSTextField *headline,*summary;
@property(strong) NSButton *start;
@property(strong) LatencyRun *run;
@property BOOL closing,quitting;
@property(strong) NSStatusItem *item;
@property(strong) NSPopover *panel;
@property(strong) NSSwitch *toggle;
@property(strong) NSTextField *detail;
@property(strong) Session *session;
@property LinkState shown;
@property BOOL busy;
@property NSUInteger iconRevision;
@end

@implementation Controller
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.session = [Session new];
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button = self.item.button;
    button.target = self;
    button.action = @selector(click:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    self.panel = [NSPopover new];
    self.panel.delegate = self;
    self.panel.behavior = NSPopoverBehaviorTransient;
    self.panel.animates = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSViewController *vc = [NSViewController new];
    vc.view = [[NSView alloc] initWithFrame:NSMakeRect(0,0,254,140)];
    NSTextField *title = [NSTextField labelWithString:@"AWDL"];
    title.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    title.frame = NSMakeRect(15,105,150,19);
    [vc.view addSubview:title];
    self.detail = [NSTextField labelWithString:@""];
    self.detail.font = [NSFont systemFontOfSize:12];
    self.detail.textColor = NSColor.secondaryLabelColor;
    self.detail.frame = NSMakeRect(15,87,169,17);
    [vc.view addSubview:self.detail];
    self.toggle = [NSSwitch new];
    [self.toggle sizeToFit];
    self.toggle.frameOrigin = NSMakePoint(238-self.toggle.frame.size.width,round(106-self.toggle.frame.size.height/2));
    self.toggle.target = self;
    self.toggle.action = @selector(change:);
    [self.toggle setAccessibilityLabel:@"AWDL"];
    [vc.view addSubview:self.toggle];
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.frame = NSMakeRect(16,76,222,1);
    [vc.view addSubview:line];
    NSButton *test=[NSButton buttonWithTitle:@"Test Wi-Fi latency…" target:self action:@selector(openTest:)];
    test.bordered=NO;
    test.alignment=NSTextAlignmentLeft;
    test.frame=NSMakeRect(17,42,220,28);
    [vc.view addSubview:test];
    NSButton *quit = [NSButton buttonWithTitle:@"Quit" target:NSApp action:@selector(terminate:)];
    quit.bordered = NO;
    quit.alignment = NSTextAlignmentLeft;
    quit.frame = NSMakeRect(17,6,220,28);
    quit.keyEquivalent = @"q";
    [vc.view addSubview:quit];
    NSTextField *key = [NSTextField labelWithString:@"⌘Q"];
    key.textColor = NSColor.secondaryLabelColor;
    key.frame = NSMakeRect(206,12,32,17);
    key.alignment = NSTextAlignmentRight;
    [vc.view addSubview:key];
    self.panel.contentViewController = vc;
    [self refresh];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *t) {
        [self refresh];
    }];
    timer.tolerance = 1;
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(sleep:)
        name:NSWorkspaceWillSleepNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(wake:)
        name:NSWorkspaceDidWakeNotification object:nil];
}
- (void)openTest:(id)sender {
    [self.panel performClose:nil];
    if (!self.window) {
        self.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,752,538)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable
            backing:NSBackingStoreBuffered defer:NO];
        self.window.releasedWhenClosed=NO;
        self.window.delegate=self;
        self.window.title=@"Wi-Fi latency";
        [self.window center];
        self.chart=[[LatencyView alloc] initWithFrame:NSMakeRect(20,82,712,376)];
        [self.window.contentView addSubview:self.chart];
        self.headline=[NSTextField labelWithString:@"Compare AWDL on and off"];
        self.headline.font=[NSFont systemFontOfSize:20 weight:NSFontWeightSemibold];
        self.headline.frame=NSMakeRect(20,493,704,28);
        [self.window.contentView addSubview:self.headline];
        NSTextField *hint=[NSTextField labelWithString:@"Three 60-second runs to your router. AWDL changes temporarily and may interrupt AirDrop."];
        hint.textColor=NSColor.secondaryLabelColor;
        hint.frame=NSMakeRect(20,466,712,21);
        [self.window.contentView addSubview:hint];
        self.summary=[NSTextField wrappingLabelWithString:@"The test restores your original AWDL setting when it finishes or you cancel. Stay on the same Wi-Fi network."];
        self.summary.frame=NSMakeRect(20,10,570,53);
        [self.window.contentView addSubview:self.summary];
        self.start=[NSButton buttonWithTitle:@"Start" target:self action:@selector(startTest:)];
        self.start.frame=NSMakeRect(616,24,120,34);
        self.start.bezelStyle=NSBezelStyleRounded;
        [self.window.contentView addSubview:self.start];
    }
    [NSApp activateIgnoringOtherApps:YES];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)startTest:(id)sender {
    if (self.run) {
        self.run.cancelled=YES;
        self.start.enabled=NO;
        self.summary.stringValue=@"Stopping and checking the original AWDL setting…";
        return;
    }
    if (self.busy) return;
    LatencyRun *run=[LatencyRun new];
    self.run=run;
    self.start.title=@"Cancel";
    self.toggle.enabled=NO;
    [self.chart update:0 samples:nil];
    self.headline.stringValue=@"Checking Wi-Fi…";
    self.summary.stringValue=@"Keep network activity similar across all three runs.";
    __weak Controller *weak=self;
    run.state=^LinkState{ return weak.currentState; };
    run.apply=^OSStatus(LinkState state){
        dispatch_async(dispatch_get_main_queue(), ^{
            weak.headline.stringValue=state==Up?@"Turning AWDL on…":@"Turning AWDL off…";
        });
        return [weak.session apply:state];
    };
    run.progress=^(int phase,double time,NSData *points){
        dispatch_async(dispatch_get_main_queue(), ^{
            [weak.chart update:phase samples:points];
            weak.headline.stringValue=[NSString stringWithFormat:@"Run %d of 3    ·    AWDL %@    ·    %d s left",phase+1,phase==1?@"off":@"on",MAX(0,60-(int)time)];
            [weak refresh];
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSString *result=[run run];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.run=nil;
            self.start.enabled=YES;
            self.start.title=@"Run again";
            self.headline.stringValue=run.restoreFailed?@"Check AWDL":run.cancelled?@"Test cancelled":@"Test result";
            self.summary.stringValue=result;
            self.item.button.image=nil;
            [self refresh];
            if (run.restoreFailed) {
                NSAlert *alert=[NSAlert new];
                alert.messageText=result;
                [alert runModal];
            }
            if(self.quitting) [NSApp replyToApplicationShouldTerminate:YES];
            else if(self.closing) { self.closing=NO; [self.window close]; }
        });
    });
}
- (BOOL)windowShouldClose:(NSWindow *)window {
    if (!self.run) return YES;
    self.closing=YES;
    [self startTest:nil];
    return NO;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (!self.run) return NSTerminateNow;
    self.quitting=YES;
    [self startTest:nil];
    return NSTerminateLater;
}
- (void)windowWillClose:(NSNotification *)note {
    self.chart=nil; self.window=nil;
}
- (void)sleep:(NSNotification *)note { self.run.cancelled=YES; }
- (void)wake:(NSNotification *)note { [self refresh]; }
- (LinkState)currentState { return readLink(); }
- (void)refresh {
    if (self.busy) return;
    LinkState state = self.currentState;
    NSStatusBarButton *button = self.item.button;
    if (state == self.shown && button.image) return;
    self.shown = state;
    self.toggle.enabled = !self.run && state != Unknown;
    self.toggle.state = state == Up ? NSControlStateValueOn : NSControlStateValueOff;
    self.detail.stringValue = state == Up ? @"On" : state == Down ? @"Off" : @"Unavailable";
    button.toolTip = [@"AWDL · " stringByAppendingString:self.detail.stringValue];
    self.iconRevision++;
    button.image = state == Unknown ? [NSImage imageWithSystemSymbolName:@"questionmark.circle"
        accessibilityDescription:button.toolTip] : radioIcon(state == Up);
    [button setAccessibilityLabel:button.toolTip];
}
- (void)animateIcon {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    NSUInteger revision = self.iconRevision;
    BOOL on = self.shown == Up;
    self.item.button.image = radioIcon(!on);
    for (int frame=1; frame<=10; frame++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, frame * 25 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (self.iconRevision != revision) return;
            CGFloat t = (on ? frame : 10-frame) / 10.0;
            self.item.button.image = radioIcon(t);
        });
    }
}
- (void)click:(id)sender {
    if (self.panel.shown) { [self.panel performClose:nil]; return; }
    [self refresh];
    [self.item.button highlight:YES];
    [self.panel showRelativeToRect:self.item.button.bounds ofView:self.item.button preferredEdge:NSMinYEdge];
}
- (void)popoverDidClose:(NSNotification *)note { [self.item.button highlight:NO]; }
- (void)change:(NSSwitch *)sender {
    if (self.busy || self.run) return;
    LinkState target = sender.state == NSControlStateValueOn ? Up : Down;
    if (self.currentState != self.shown) { [self refresh]; return; }
    self.busy = YES;
    sender.enabled = NO;
    self.detail.stringValue = @"Updating…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        OSStatus result = [self.session apply:target];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            self.item.button.image = nil;
            [self refresh];
            if (!result && self.shown == target) [self animateIcon];
            if (result != errAuthorizationCanceled && self.shown != target) {
                NSAlert *alert = [NSAlert new];
                alert.messageText = @"AWDL didn’t change state";
                alert.informativeText = result == 0 ? @"macOS may have changed the setting. Try again." : [NSString stringWithFormat:@"Try the switch again. Error code %d.", (int)result];
                [alert runModal];
            }
        });
    });
}
@end

int main(void) {
    @autoreleasepool {
        signal(SIGPIPE, SIG_IGN);
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) Controller *controller = [Controller new];
        app.delegate = controller;
        [app run];
    }
    return 0;
}
