// One worker owns the socket and samples. The UI only receives immutable snapshots.
#import <SystemConfiguration/SystemConfiguration.h>
#include <arpa/inet.h>
#include <netinet/ip.h>
#include <time.h>
#include <sys/ioctl.h>
#include <sys/sockio.h>

typedef struct { double time, ms; } Sample;
typedef struct { Sample points[1700]; int count; } Minute;
typedef struct { int sent, received, spikes; double p95, rate, loss, rhythm; } Stats;

static Stats summarize(const Minute *m) {
    Stats s = {0};
    double values[1700], x=0, y=0;
    for (int i=0; i<m->count; i++) {
        Sample p=m->points[i];
        if (p.time<15) continue;
        s.sent++;
        if (p.ms<0) continue;
        values[s.received++]=p.ms;
        if (p.ms>20) {
            s.spikes++;
            double phase=2*M_PI*p.time/.524288;
            x+=cos(phase); y+=sin(phase);
        }
    }
    if (s.received) {
        qsort_b(values,s.received,sizeof(double),^int(const void *a,const void *b){
            double d=*(const double *)a-*(const double *)b;
            return (d>0)-(d<0);
        });
        s.p95=values[(int)ceil(.95*s.received)-1];
        s.rate=(double)s.spikes/s.received;
        s.loss=1-(double)s.received/s.sent;
        // Rayleigh statistic at a fixed period. Scale by sample count so a
        // small cluster cannot dominate the result. This is a descriptive flag.
        if (s.spikes>=20) s.rhythm=(x*x+y*y)/s.spikes;
    }
    return s;
}

static NSString *interpret(const Minute *minutes) {
    Stats a=summarize(minutes), b=summarize(minutes+1), c=summarize(minutes+2);
    if (MIN(a.received,MIN(b.received,c.received))<600 || MAX(a.loss,MAX(b.loss,c.loss))>.02)
        return @"Inconclusive. Too few replies or more than 2% packet loss.";
    double low=MIN(a.rate,c.rate), high=MAX(a.rate,c.rate);
    if (low>=.05 && b.rate<=low*.5 && b.p95+10<=MIN(a.p95,c.p95))
        return @"AWDL off reduced p95 by at least 10 ms and cut the share of slow replies by at least half compared with both On runs.";
    if (high<=b.rate+.02 && MAX(a.p95,c.p95)<=b.p95+5)
        return @"No clear improvement with AWDL off. You can leave it on.";
    return @"Inconclusive. Try again when network traffic is steady.";
}

static NSDictionary *primaryRoute(void) {
    return CFBridgingRelease(SCDynamicStoreCopyValue(NULL,CFSTR("State:/Network/Global/IPv4")));
}

static BOOL wifiInterface(NSString *name) {
    NSArray *interfaces=CFBridgingRelease(SCNetworkInterfaceCopyAll());
    for (id object in interfaces) {
        SCNetworkInterfaceRef iface=(__bridge SCNetworkInterfaceRef)object;
        if ([name isEqual:(__bridge NSString *)SCNetworkInterfaceGetBSDName(iface)])
            return [(__bridge NSString *)SCNetworkInterfaceGetInterfaceType(iface)
                    isEqual:(__bridge NSString *)kSCNetworkInterfaceTypeIEEE80211];
    }
    return NO;
}

static double secondsNow(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9; }

typedef struct { uint8_t type,code; uint16_t checksum,identifier,index; uint32_t nonce; } Echo;

static int routerSocket(NSDictionary *route) {
    NSString *name=route[@"PrimaryInterface"], *router=route[@"Router"];
    if (!name || !router || !wifiInterface(name)) return -1;
    unsigned idx=if_nametoindex(name.UTF8String);
    struct sockaddr_in addr={.sin_len=sizeof(addr),.sin_family=AF_INET};
    if (!idx || inet_pton(AF_INET,router.UTF8String,&addr.sin_addr)!=1) return -1;
    int fd=socket(AF_INET,SOCK_DGRAM,IPPROTO_ICMP);
    if (fd<0) return -1;
    if (setsockopt(fd,IPPROTO_IP,IP_BOUND_IF,&idx,sizeof(idx)) ||
        connect(fd,(struct sockaddr *)&addr,sizeof(addr)) || fcntl(fd,F_SETFL,O_NONBLOCK)) {
        close(fd); return -1;
    }
    return fd;
}

static BOOL sendProbe(int fd, uint32_t nonce, int i) {
    Echo p={.type=8,.identifier=htons(getpid()),.index=htons(i),.nonce=nonce};
    uint16_t words[sizeof(p)/2];
    memcpy(words,&p,sizeof(p));
    uint32_t sum=0;
    for (int k=0;k<sizeof(words)/2;k++) sum+=words[k];
    while (sum>>16) sum=(sum&65535)+(sum>>16);
    p.checksum=~sum;
    return send(fd,&p,sizeof(p),0)==sizeof(p);
}

static void receiveProbe(int fd,uint32_t nonce,Minute *m,double start) {
    uint8_t buf[512];
    ssize_t n=recv(fd,buf,sizeof(buf),0);
    if (n<=0) return;
    int offset=(buf[0]>>4)==4 ? (buf[0]&15)*4 : 0;
    if (n<offset+(int)sizeof(Echo)) return;
    Echo p;
    memcpy(&p,buf+offset,sizeof(p));
    int i=ntohs(p.index);
    if (!p.type && !p.code && nonce==p.nonce && i<m->count && m->points[i].ms<0)
        m->points[i].ms=(secondsNow()-start-m->points[i].time)*1000;
}

@interface LatencyRun : NSObject
@property(atomic) BOOL cancelled;
@property(copy) LinkState (^state)(void);
@property(copy) OSStatus (^apply)(LinkState);
@property(copy) void (^progress)(int,double,NSData *);
@property BOOL restoreFailed;
@property LinkState original;
- (NSString *)run;
@end

@implementation LatencyRun
- (NSString *)measure:(int)phase route:(NSDictionary *)route minute:(Minute *)m {
    if (![primaryRoute() isEqual:route]) return @"Inconclusive. The network changed.";
    int fd=routerSocket(route);
    if (fd<0) return @"Inconclusive. Cannot reach the Wi-Fi router.";
    uint32_t nonce=arc4random();
    double start=secondsNow(), next=0, update=0, check=0, previous=0;
    NSString *error=nil;
    int replies=0;
    while (!self.cancelled) @autoreleasepool {
        double t=secondsNow()-start;
        struct ifreq link={.ifr_name="awdl0"};
        if (t-previous>1 || ioctl(fd,SIOCGIFFLAGS,&link) ||
            !!(link.ifr_flags & IFF_UP)!=(phase!=1)) {
            error=@"Inconclusive. Sampling paused or AWDL changed unexpectedly."; break;
        }
        previous=t;
        if (t>=check || t>=60) {
            if (![primaryRoute() isEqual:route]) { error=@"Inconclusive. The network changed."; break; }
            check=t+1;
        }
        if (t>=60 && (replies==m->count || t>=61)) break;
        if (t>=next && t<60) {
            if (m->count>=1700 || !sendProbe(fd,nonce,m->count)) {
                error=@"Inconclusive. Could not send a ping to the router."; break;
            }
            m->points[m->count++]=(Sample){t,-1};
            next=t+.036+arc4random_uniform(28001)/1e6;
        }
        if (t>=update) {
            // Do not count in-flight requests as lost while plotting.
            Minute snapshot=*m;
            while(snapshot.count && t-snapshot.points[snapshot.count-1].time<1) snapshot.count--;
            self.progress(phase,t,[NSData dataWithBytes:&snapshot length:sizeof(snapshot)]);
            update=t+.4;
            replies=0;
            for (int j=0;j<m->count;j++) replies+=m->points[j].ms>=0;
            if (t>5 && !replies) { error=@"Inconclusive. The router did not respond to pings."; break; }
        }
        struct pollfd p={fd,POLLIN,0};
        int ready=poll(&p,1,t>=60?40:MAX(1,ceil((next-t)*1000)));
        if (ready>0 && (p.revents&POLLIN)) receiveProbe(fd,nonce,m,start);
        else if (ready>0 || (ready<0 && errno!=EINTR)) { error=@"Inconclusive. Router connection interrupted."; break; }
    }
    close(fd);
    if (!error && !self.cancelled) self.progress(phase,60,[NSData dataWithBytes:m length:sizeof(*m)]);
    return error;
}
- (NSString *)run {
    NSDictionary *route=primaryRoute();
    int fd=routerSocket(route);
    if (fd<0) return @"Use Wi-Fi as the primary IPv4 connection. Check your VPN and Wi-Fi settings.";
    close(fd);
    return [self compare:route];
}
- (BOOL)routeMatches:(NSDictionary *)route { return [primaryRoute() isEqual:route]; }
- (NSString *)compare:(NSDictionary *)route {
    self.original=self.state();
    if (self.original==Unknown) return @"AWDL is unavailable.";
    Minute minutes[3]={0};
    NSString *error=nil;

    for (int phase=0;phase<3 && !self.cancelled;phase++) {
        if (![self routeMatches:route]) { error=@"Inconclusive. The network changed."; break; }
        LinkState target=phase==1?Down:Up;
        if (self.state()!=target) {
            if (self.apply(target) || self.state()!=target) {
                error=@"Inconclusive. Could not set the requested AWDL state."; break;
            }
        }
        if (self.cancelled) break;
        error=[self measure:phase route:route minute:&minutes[phase]];
        if (error) break;
    }
    if (self.state()!=self.original) {
        self.apply(self.original);
        self.restoreFailed=self.state()!=self.original;
    }
    if (self.restoreFailed) return self.original==Up ? @"Restore failed. Turn AWDL back on manually." : @"Restore failed. Turn AWDL off manually.";
    if (self.cancelled) return @"Test cancelled.";
    return error ?: interpret(minutes);
}
@end
