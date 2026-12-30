#pragma once
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL validField(id value) {
    return [value isKindOfClass:NSString.class] &&
        [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length &&
        [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

// Read only regular, bounded JSON files directly inside the mode directory.
// Refuse symlinks, including a home mode path redirected into Documents.
static NSArray<NSDictionary *> *readModes(NSString *path) {
    int directory = open(path.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC);
    if (directory < 0) return nil;
    DIR *dir = fdopendir(directory);
    if (!dir) { close(directory); return nil; }
    NSMutableDictionary *choices = [NSMutableDictionary dictionary];
    struct dirent *entry;
    while ((entry = readdir(dir))) @autoreleasepool {
        NSString *file = [NSString stringWithUTF8String:entry->d_name];
        if (!file || [file hasPrefix:@"."] || ![file.pathExtension.lowercaseString isEqual:@"json"]) continue;
        int fd = openat(directory, entry->d_name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        struct stat info;
        NSData *data = nil;
        if (!fstat(fd, &info) && S_ISREG(info.st_mode) && info.st_size > 0 && info.st_size <= 1024*1024) {
            NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:NO];
            data = [handle readDataUpToLength:info.st_size error:NULL];
        }
        close(fd);
        id mode = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![mode isKindOfClass:NSDictionary.class] || !validField(mode[@"name"]) ||
            !validField(mode[@"key"]) || !validField(mode[@"type"]) ||
            [mode[@"type"] caseInsensitiveCompare:@"meeting"] == NSOrderedSame) continue;
        choices[mode[@"key"]] = @{@"name": mode[@"name"], @"key": mode[@"key"]};
    }
    closedir(dir);
    return [choices.allValues sortedArrayUsingDescriptors:@[
        [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedStandardCompare:)],
        [NSSortDescriptor sortDescriptorWithKey:@"key" ascending:YES]
    ]];
}

static NSURL *modeURL(NSString *key) {
    if (!validField(key)) return nil;
    NSCharacterSet *safe = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    NSString *encoded = [key stringByAddingPercentEncodingWithAllowedCharacters:safe];
    return encoded ? [NSURL URLWithString:[@"superwhisper://mode?key=" stringByAppendingString:encoded]] : nil;
}
