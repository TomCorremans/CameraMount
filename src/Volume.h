#import <Foundation/Foundation.h>

@interface Photo : NSObject
@property NSString *name, *folder;
@property NSDate *date;
// nil selects camera grouping. An empty array places an MTP item at the root.
@property(copy) NSArray<NSString *> *parents;
@property BOOL directory;
@property uint64_t size;
@property(copy) NSData * (^read)(uint64_t offset, NSUInteger length);
@end

// A read-only, synthetic FAT32 superfloppy. Only metadata lives in memory.
@interface Volume : NSObject
@property(readonly) uint64_t length;
@property(readonly) NSUInteger count;
@property(atomic) BOOL offline;
- (instancetype)initWithFiles:(NSArray<Photo *> *)files label:(NSString *)label;
- (NSData *)dataAt:(uint64_t)offset length:(NSUInteger)size;
@end
