import Foundation

/// Mapping for the 收藏 tab (kept apart from `ZhihuMapper`): folders with the extra fields
/// the redesigned screen needs (`is_default`, follower count, creator).
enum CollectionsMapper {
    static func folder(_ j: JSONValue) -> CollectionFolder? {
        guard var folder = ZhihuMapper.collectionFolder(j) else { return nil }
        folder.isDefault = j["is_default"].bool ?? false
        folder.followerCount = j["follower_count"].intValue
        let creator = j["creator"]["name"].stringValue
        folder.creatorName = creator.isEmpty ? nil : creator
        return folder
    }

    static func folders(_ j: JSONValue) -> Page<CollectionFolder> {
        ZhihuMapper.page(j, items: j["data"].array.compactMap(folder))
    }
}
