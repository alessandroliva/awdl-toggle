#define main app_main
#import "AWDL.m"
#undef main
#include <assert.h>
#include <sys/socket.h>
#include <sys/wait.h>

static LinkState mock = Up;
@interface FakeController : Controller
@end
@implementation FakeController
- (LinkState)currentState { return mock; }
@end
@interface FakeSession : Session
@end
@implementation FakeSession
- (OSStatus)apply:(LinkState)target { mock = target; return 0; }
@end
#import "latency-tests.h"
int main(void) {
 @autoreleasepool {
    testLatency();
    int pair[2];
    assert(socketpair(AF_UNIX,SOCK_STREAM,0,pair)==0);
    NSString *script = [@LOOP stringByReplacingOccurrencesOfString:@"/sbin/ifconfig" withString:@"/usr/bin/true"];
    const char *cmd = script.UTF8String;
    pid_t pid=fork();
    if (!pid) {
        close(pair[0]); dup2(pair[1],0); dup2(pair[1],1);
        execl("/bin/sh","sh","-p","-c",cmd,NULL); _exit(1);
    }
    close(pair[1]);
    Session *session=[Session new];
    session.channel=fdopen(pair[0],"r+");
    assert([session apply:Down]==0 && [session apply:Up]==0);
    assert([session apply:Unknown]!=0);
    [session close];
    int status;
    assert(waitpid(pid,&status,0)==pid && status==0);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    assert(![radioIcon(0).TIFFRepresentation isEqual:radioIcon(1).TIFFRepresentation]);
    Controller *c=[FakeController new];
    [c applicationDidFinishLaunching:[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:NSApp]];
    c.session=[FakeSession new];
    c.panel.animates=NO;
    [NSApp finishLaunching];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
    [c click:nil];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
    NSLog(@"shown %d state %ld icon %@ frame %@",c.panel.shown,(long)c.toggle.state,c.item.button.image,NSStringFromRect(c.item.button.bounds));
    assert(c.panel.shown && c.toggle.state==1 && c.item.button.image);
    for(int i=0;i<2;i++) {
        [c.toggle performClick:nil];
        for(int j=0;j<50 && c.busy;j++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(!c.busy && c.toggle.state==i && mock==(i?Up:Down));
        assert([c.detail.stringValue isEqualToString:i ? @"On" : @"Off"]);
        assert([c.item.button.toolTip isEqualToString:i ? @"AWDL · On" : @"AWDL · Off"]);
    }
    [c click:nil];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
    assert(!c.panel.shown);
    assert([c.item.button.image.TIFFRepresentation isEqual:radioIcon(1).TIFFRepresentation]);
    puts("OK");
 }
}
