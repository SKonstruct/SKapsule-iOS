#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SKServerProblem) {
    SKServerProblemNone = 0,
    SKServerProblemName,
    SKServerProblemDuplicate,
    SKServerProblemHost,
    SKServerProblemPort,
    SKServerProblemKey,
    SKServerProblemURL,
};

extern NSString *const SKServerIdKey;          ///< string
extern NSString *const SKServerNameKey;        ///< string
extern NSString *const SKServerHostKey;        ///< string
extern NSString *const SKServerPortKey;        ///< NSNumber
extern NSString *const SKServerPublicKeyKey;   ///< string, "modulus#exponent" in hex; blank uses Official's
extern NSString *const SKServerClientURLKey;   ///< string, optional; blank uses Official's
extern NSString *const SKServerContentURLKey;  ///< string, optional; blank uses Official's

/// A server is only connection settings: the stock client is pointed at it by rewriting the keys in code/config.jar's
/// deployment.properties, as KnightLauncher does.
@interface SKServers : NSObject

+ (NSArray<NSDictionary *> *)servers;
+ (nullable NSDictionary *)selectedServer;
+ (void)selectServerWithId:(nullable NSString *)serverId;
+ (void)saveServer:(NSDictionary *)server;
+ (void)deleteServerWithId:(NSString *)serverId;
+ (NSString *)newServerId;

+ (SKServerProblem)validateServer:(NSDictionary *)server against:(NSArray<NSDictionary *> *)others;

+ (NSString *)clientRootForURL:(NSString *)url;

+ (NSDictionary<NSString *, NSString *> *)connectionPropertiesForServer:(nullable NSDictionary *)server;

/// Replaces existing lines for those keys in place, appends missing ones, keeps every other line.
+ (NSString *)propertiesText:(NSString *)text withValues:(NSDictionary<NSString *, NSString *> *)values;
+ (nullable NSString *)valueForKey:(NSString *)key inPropertiesText:(NSString *)text;

+ (nullable NSString *)manifestVersionInText:(nullable NSString *)text;

/// The game's updater would replace config.jar after our edit and the game would silently connect to Official. An
/// unreachable or unreadable manifest counts as no update, so an offline private server still launches. Blocks: call
/// off the main queue.
+ (BOOL)updatePendingForGameAtPath:(NSString *)skPath;

/// An untouched jar is not rewritten. Error code 1 means the jar is missing (game not installed); on any failure the
/// original is left as it was. Call off the main queue.
+ (BOOL)applyServer:(nullable NSDictionary *)server
        toConfigJar:(NSString *)jarPath
              error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
