#import <Foundation/Foundation.h>

@interface M5UltimateWrapper : NSObject

// SMC Spoofing (Thermal limit bypass)
+ (void)startSMCM5Ultimate;
+ (void)stopSMCM5Ultimate;

// ANE Bridge (Bare-metal memory mapping)
+ (BOOL)initANEBridge;

// ❄️ SMC Hardware Fan Override (Proactive Cooling)
+ (void)setMaxCooling:(BOOL)enable;
+ (BOOL)isMaxCoolingEnabled;
+ (float)getFanRPM;

// ⚡️ macOS CLPC High Power Performance Shield
+ (void)setHighPowerShield:(BOOL)enable;
+ (BOOL)isHighPowerShieldEnabled;

// ⚡️ Multi-Mac Heterogeneous Cluster
+ (int)getClusterModeCount;
+ (NSDictionary *)getClusterModeInfo:(int)modeId;
+ (NSDictionary *)generateClusterPlanForMode:(int)modeId
                                      engine:(int)engineId
                                   modelPath:(NSString *)modelPath
                                 totalLayers:(NSInteger)layers;
+ (void)startClusterDiscoveryWithPort:(int)port;
+ (void)stopClusterDiscovery;
+ (int)getDiscoveredPeerCount;
+ (NSDictionary *)getDiscoveredPeerAtIndex:(int)index;

// ⚡️ 60-Second Real-Time TFLOPS Stress Benchmark
+ (void)startTFlopsBenchmarkWithMode:(int)mode durationSec:(int)sec;
+ (void)stopTFlopsBenchmark;
+ (NSDictionary *)getTFlopsBenchmarkStatus;

@end
