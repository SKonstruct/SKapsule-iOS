#pragma once

// The game's own preferences (java.util.prefs node "projectx"). The same rules as Android's PrefsInstaller.kt.
#import <Foundation/Foundation.h>

/// Its presence means the graphics below were set once, so what a player changes after that stays.
static NSString *const SKGraphicsMarker = @".skapsule-graphics-set";

// Exact shape FileSystemPreferences writes, keys in its alphabetical order. SK's stock defaults force the Guest intro.
static NSString *const SKGamePrefsDefaults = @"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n"
                                             @"<!DOCTYPE map SYSTEM \"http://java.sun.com/dtd/preferences.dtd\">\n"
                                             @"<map MAP_XML_VERSION=\"1.0\">\n"
                                             @"  <entry key=\"anonymous_logon\" value=\"false\"/>\n"
                                             @"  <entry key=\"auto_target\" value=\"false\"/>\n"
                                             @"  <entry key=\"compatibility_mode\" value=\"false\"/>\n"
                                             @"  <entry key=\"cull_transients_prod\" value=\"true\"/>\n"
                                             @"  <entry key=\"interface_gain\" value=\"1.0\"/>\n"
                                             @"  <entry key=\"render_effects\" value=\"true\"/>\n"
                                             @"  <entry key=\"render_quality\" value=\"LOW\"/>\n"
                                             @"</map>\n";

static inline NSString *SKGamePrefsWithEntry(NSString *text, NSString *key, NSString *value) {
    NSString *entry = [NSString stringWithFormat:@"  <entry key=\"%@\" value=\"%@\"/>\n</map>", key, value];
    return [text stringByReplacingOccurrencesOfString:@"</map>" withString:entry];
}

/// What a returning player's file needs; a damaged one is returned as it is.
static inline NSString *SKGamePrefsMigrated(NSString *text, BOOL setGraphics) {
    if ([text rangeOfString:@"</map>"].location == NSNotFound) return text;
    // A missing key leaves Auto Target at the game's default (on).
    if ([text rangeOfString:@"key=\"auto_target\""].location == NSNotFound)
        text = SKGamePrefsWithEntry(text, @"auto_target", @"false");
    // Off by the game's default.
    if ([text rangeOfString:@"key=\"cull_transients_prod\""].location == NSNotFound)
        text = SKGamePrefsWithEntry(text, @"cull_transients_prod", @"true");
    if (!setGraphics) return text;
    for (NSArray<NSString *> *item in @[@[@"compatibility_mode", @"false"], @[@"render_effects", @"true"]]) {
        NSString *pattern = [NSString stringWithFormat:@"(<entry\\s+key=\"%@\"\\s+value=\")[^\"]*(\")", item[0]];
        if ([text rangeOfString:pattern options:NSRegularExpressionSearch].location == NSNotFound)
            text = SKGamePrefsWithEntry(text, item[0], item[1]);
        else
            text = [text stringByReplacingOccurrencesOfString:pattern
                                                   withString:[NSString stringWithFormat:@"$1%@$2", item[1]]
                                                      options:NSRegularExpressionSearch
                                                        range:NSMakeRange(0, text.length)];
    }
    // A quality the player already has stays.
    if ([text rangeOfString:@"key=\"render_quality\""].location == NSNotFound)
        text = SKGamePrefsWithEntry(text, @"render_quality", @"LOW");
    return text;
}

/// Before the JVM starts. userPrefsRoot is -Djava.util.prefs.userRoot (JavaLauncher.m) plus the JDK's
/// ".java/.userPrefs".
static inline BOOL SKGamePrefsPrepare(NSString *userPrefsRoot, NSError **error) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *file = [userPrefsRoot stringByAppendingPathComponent:@"projectx/prefs.xml"];
    NSString *marker = [userPrefsRoot stringByAppendingPathComponent:SKGraphicsMarker];
    NSString *text = SKGamePrefsDefaults;
    if ([files fileExistsAtPath:file]) {
        NSString *old = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:error];
        // A damaged file is left alone, and this is tried again once the game has written a new one.
        if (!old || [old rangeOfString:@"</map>"].location == NSNotFound) return NO;
        text = SKGamePrefsMigrated(old, ![files fileExistsAtPath:marker]);
        if ([text isEqualToString:old]) text = nil;
    } else if (![files createDirectoryAtPath:file.stringByDeletingLastPathComponent
                   withIntermediateDirectories:YES
                                    attributes:nil
                                         error:error]) {
        return NO;
    }
    if (text && ![text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:error]) return NO;
    return [files fileExistsAtPath:marker] || [NSData.data writeToFile:marker options:0 error:error];
}
