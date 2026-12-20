@interface LatencyView : NSView {
    Minute runs[3];
}
- (void)update:(int)i samples:(NSData *)data;
@end

@implementation LatencyView
- (BOOL)isFlipped { return YES; }
- (void)update:(int)i samples:(NSData *)data {
    if (data) [data getBytes:&runs[i] length:sizeof(Minute)];
    else memset(runs,0,sizeof(runs));
    self.needsDisplay=YES;
}
static void caption(NSString *text,CGFloat x,CGFloat y,NSColor *color,CGFloat size) {
    [text drawAtPoint:NSMakePoint(x,y) withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:NSFontWeightMedium],NSForegroundColorAttributeName:color}];
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.blackColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:14 yRadius:14] fill];
    NSColor *gray=[NSColor colorWithWhite:.76 alpha:1];
    caption(@"Round-trip time to the Wi-Fi router (ms)",18,14,gray,13);
    double top=150;
    for(int k=0;k<3;k++) for(int j=0;j<runs[k].count;j++)
        top=MAX(top,ceil(runs[k].points[j].ms/50)*50);
    for(int k=0;k<3;k++){
        CGFloat x=48+222*k;
        NSColor *ink=k==1?[NSColor colorWithSRGBRed:.39 green:.88 blue:.59 alpha:1]:NSColor.whiteColor;
        caption(@[@"On",@"Off",@"Back on"][k],x,43,ink,14);
        [[NSColor colorWithWhite:.14 alpha:1] setFill];
        NSRectFill(NSMakeRect(x,73,50,130));
        for(int j=0;j<=5;j++){
            CGFloat y=203-26*j;
            [[NSColor colorWithWhite:.26 alpha:1] setFill];
            NSRectFill(NSMakeRect(x,y,200,1));
            if(!k) caption([NSString stringWithFormat:@"%.0f",top*j/5],12,y-7,gray,11);
        }
        caption(@"0",x,210,gray,11); caption(@"60 s",x+175,210,gray,11);
        NSBezierPath *path=[NSBezierPath bezierPath];
        for(int j=0;j<runs[k].count;j++){
            Sample p=runs[k].points[j];
            if(p.ms>=0) [path appendBezierPathWithOvalInRect:NSMakeRect(x+200*p.time/60-1.2,202-130*p.ms/top,2.4,2.4)];
        }
        [ink setFill]; [path fill];
        Stats s=summarize(&runs[k]);
        if(s.received){
            caption([NSString stringWithFormat:@"p95   %.1f ms",s.p95],x,241,ink,15);
            caption([NSString stringWithFormat:@"Over 20 ms   %.1f%%",100*s.rate],x,265,gray,12);
            caption([NSString stringWithFormat:@"Packet loss   %.1f%%",100*s.loss],x,284,gray,12);
            caption(s.rhythm>=12?@"~524 ms pattern":s.spikes<20?@"Too few spikes for timing":@"No clear 524 ms pattern",x,303,gray,12);
        }
    }
    caption(@"Shaded areas show the first 15 seconds. The figures below each plot use the last 45 seconds.",18,343,gray,12);
}
@end
