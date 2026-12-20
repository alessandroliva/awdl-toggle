@interface Scenario : LatencyRun
@property int stopAt;
@property BOOL drift;
@property BOOL failRestore;
@property LinkState link;
@end
@implementation Scenario
- (BOOL)routeMatches:(NSDictionary *)route { return YES; }
- (NSString *)measure:(int)i route:(NSDictionary *)route minute:(Minute *)m {
    assert(self.link==(i==1?Down:Up));
    if(i==self.stopAt) {
        if(self.drift){self.link=Up;return @"Interrupted";}
        self.cancelled=YES;
    }
    for(int j=0;j<900;j++){
        m->points[m->count++]=(Sample){15+j*.05,i!=1 && j%7==0?70:3};
    }
    return nil;
}
@end
static void testLatency(void){
    for(int start=Down;start<=Up;start++) for(int stop=-1;stop<3;stop++){
        Scenario *r=[Scenario new];
        r.link=start; r.stopAt=stop;
        __weak Scenario *weak=r;
        r.state=^LinkState{ return weak.link; };
        r.apply=^OSStatus(LinkState t){weak.link=t;return 0;};
        NSString *result=[r compare:@{}];
        assert([result hasPrefix:stop<0?@"AWDL off":@"Test cancelled"]);
        assert(r.link==start && !r.restoreFailed);
        if(stop==1){
            r.cancelled=NO; r.drift=YES;
            assert([[r compare:@{}] isEqual:@"Interrupted"] && r.link==start);
            if(start==Up){
                r.drift=NO;
                r.apply=^OSStatus(LinkState t){if(t==Up)return -1;weak.link=t;return 0;};
                [r compare:@{}];
                assert(r.restoreFailed);
            }
        }
    }
    Minute m[3]={0};
    assert([interpret(m) hasPrefix:@"Inconclusive"]);
    for(int i=0;i<3;i++) for(int j=0;j<1200;j++)
        m[i].points[m[i].count++]=(Sample){j*.05,j<300?95:4};
    assert([interpret(m) hasPrefix:@"No clear"]);
    Minute regular={0};
    for(int i=0;i<80;i++){
        regular.points[regular.count++]=(Sample){15+i*.524288,50};
        regular.points[regular.count++]=(Sample){15+i*.524288+.19,55};
    }
    assert(summarize(&regular).rhythm>=12);
    assert(summarize(m).rhythm==0);
    assert(summarize(m).p95==4);
    for(int j=300;j<400;j++) m[1].points[j].ms=-1;
    assert([interpret(m) hasPrefix:@"Inconclusive"]);
}
