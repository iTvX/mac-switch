#ifndef CPowerUI_h
#define CPowerUI_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Typed access to the macOS charge limit that System Settings controls
/// (PowerUI.framework's PowerUISmartChargeClient, which talks to PowerUIAgent).
/// The framework is private, so it is loaded at run time and every selector's
/// type encoding is checked before it is called.
@interface MSChargeLimitClient : NSObject

/// nil when the framework, the class, or a required selector is missing or has
/// an unexpected signature. Never throws.
+ (nullable instancetype)clientNamed:(NSString *)name;

- (instancetype)init NS_UNAVAILABLE;

/// Whether this Mac reports support for a manual charge limit.
- (BOOL)isChargeLimitSupported;

/// Reads the agent's limit (percent) and whether the limit is switched on.
- (BOOL)readLimit:(NSInteger *)limit enabled:(BOOL *)enabled error:(NSError **)error;

/// Switches the limit feature on at whatever target the agent holds.
- (BOOL)enableLimit:(NSError **)error;

/// Switches the limit off and withdraws its registration.
- (BOOL)disableLimit:(NSError **)error;

/// 1 when Optimized Battery Charging is on, 0 when off, -1 when unknown.
- (NSInteger)optimizedChargingState;

@end

NS_ASSUME_NONNULL_END

#endif
