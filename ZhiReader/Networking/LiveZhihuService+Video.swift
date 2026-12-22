import Foundation

/// Embedded answer videos: `POST api/v4/video/play_info` (as Zhihu++'s web player does), falling back to
/// the older `lens.zhihu.com` playlist.
extension LiveZhihuService {
    func videoPlayURL(videoID: String, contentID: String, contentType: String) async throws -> URL {
        var options = ZhihuHTTPClient.Options()
        options.signed = false
        options.headers = ["x-app-za": "OS=webplayer", "x-referer": ""]
        let playInfo = URL(string: "https://www.zhihu.com/api/v4/video/play_info?r=\(segment(videoID))")!
        if let json = try? await http.post(playInfo, json: [
            "content_id": contentID,
            "content_type_str": contentType,
            "video_id": videoID,
            "scene_code": "answer_detail_web",
            "is_only_video": true,
        ], options: options), let url = Self.bestPlayURL(json) {
            return url
        }
        var lens = ZhihuHTTPClient.Options()
        lens.signed = false
        let json = try await http.getJSON(URL(string: "https://lens.zhihu.com/api/v4/videos/\(segment(videoID))")!, options: lens)
        if let url = Self.bestPlayURL(json) { return url }
        throw ZhihuError.decoding("这个视频暂时无法播放")
    }

    /// Highest-bitrate MP4 from `video_play.playlist.mp4[]`, else `playlist.{FHD,HD,SD,LD}.play_url`.
    static func bestPlayURL(_ json: JSONValue) -> URL? {
        let mp4 = json["video_play"]["playlist"]["mp4"].array
        if let best = mp4.max(by: { $0["bitrate"].intValue < $1["bitrate"].intValue }) {
            let url = best["url"].array.first?.string ?? best["url"].string
            if let url, let parsed = URL(string: url) { return parsed }
        }
        let playlist = json["playlist"]
        for quality in ["FHD", "HD", "SD", "LD", "fhd", "hd", "sd", "ld"] {
            if let url = playlist[quality]["play_url"].string, let parsed = URL(string: url) { return parsed }
        }
        return nil
    }
}
