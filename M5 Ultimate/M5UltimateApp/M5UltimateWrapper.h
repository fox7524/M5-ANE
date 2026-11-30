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

@end
