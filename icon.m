#import <Cocoa/Cocoa.h>

static void ink(unsigned rgb) {
    [[NSColor colorWithSRGBRed:(rgb>>16)/255.0 green:((rgb>>8)&255)/255.0
                        blue:(rgb&255)/255.0 alpha:1] set];
}
static void disc(int x,int y,int r,unsigned color) {
    ink(color);
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-r,y-r,2*r,2*r)] fill];
}

static void draw(void) {
    NSBezierPath *tile=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100,100,824,824) xRadius:188 yRadius:188];
    [tile addClip];
    ink(0xFFFFFF); [tile fill];
    unsigned colors[]={0xF24D35,0xFF9C24,0x3E58EB,0x17B69D};
    for(int side=0;side<2;side++) for(int i=0;i<2;i++){
        int r=156+124*i;
        NSBezierPath *p=[NSBezierPath bezierPath];
        [p appendBezierPathWithArcWithCenter:NSMakePoint(512,512) radius:r startAngle:180*side-49 endAngle:180*side+49];
        p.lineWidth=88; p.lineCapStyle=NSLineCapStyleRound;
        ink(colors[side*2+i]); [p stroke];
    }
    disc(512,512,70,0x171932);
}

// Seeded monochrome grain. Keep the edges transparent and small sizes clean.
static void grain(NSBitmapImageRep *rep,int w) {
    if (w<64) return;
    uint32_t seed=47;
    int pattern[48][48];
    for(int y=0;y<48;y++) for(int x=0;x<48;x++){
        seed=1664525*seed+1013904223;
        pattern[y][x]=((int)(seed>>24)+(int)((seed>>16)&255)-255)/(w>=256?10:14);
    }
    for(int y=0;y<w;y++) for(int x=0;x<w;x++){
        unsigned char *p=rep.bitmapData+y*rep.bytesPerRow+x*4;
        // Skip the white tile and transparent edges.
        if(p[3]!=255 || (p[0]>215 && p[1]>200 && p[2]>180)) continue;
        int noise=pattern[y%48][x%48];
        for(int c=0;c<3;c++) p[c]=MIN(255,MAX(0,p[c]+noise));
    }
}
int main(void) {
 @autoreleasepool {
    for(int n=16;n<=512;n*=2) {
        if(n==64) continue;
        for(int scale=1;scale<=2;scale++){
            int w=n*scale;
            NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:w bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
            NSAffineTransform *t=[NSAffineTransform transform];
            [t scaleBy:w/1024.0]; [t concat];
            draw();
            [NSGraphicsContext restoreGraphicsState];
            grain(rep,w);
            NSString *file=[NSString stringWithFormat:@"AWDL.iconset/icon_%dx%d%@.png",n,n,scale==2?@"@2x":@""];
            if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES]) return 1;
        }
    }
 }
}
