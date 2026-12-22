import CryptoKit
import Foundation

/// 写回答: image upload and answer publishing, following Zhihu++'s web-editor flow
/// (`editor/ZhihuImageUpload.kt`, `ui/WriteAnswerScreen.kt`).
extension LiveZhihuService {
    // MARK: Existing answer

    /// The signed-in user's own (not deleted) answer to the question, if any.
    func myAnswerID(questionID: String) async throws -> String? {
        var options = ZhihuHTTPClient.Options()
        options.signed = false
        let url = ZhihuURL.make("https://api.zhihu.com/questions/\(segment(questionID))",
                                query: [("include", "relationship,relationship.my_answer")])
        let mine = try await http.getJSON(url, options: options)["relationship"]["my_answer"]
        guard mine.isObject, mine["is_deleted"].bool != true else { return nil }
        return mine["answer_id"].idString
    }

    // MARK: Images

    /// 1) POST `api.zhihu.com/images` for an image id (+ an OSS token when the bytes are new),
    /// 2) PUT the JPEG to `zhihu-pics-upload.zhimg.com/v2-{md5}`, 3) poll until it is processed.
    func uploadImage(jpeg: Data, width: Int, height: Int) async throws -> UploadedImage {
        let hash = Insecure.MD5.hash(data: jpeg).map { String(format: "%02x", $0) }.joined()
        var plain = ZhihuHTTPClient.Options()
        plain.signed = false

        let apply = try await http.post(URL(string: "https://api.zhihu.com/images")!,
                                        json: ["image_hash": hash, "source": "article"], options: plain)
        let file = apply["upload_file"]
        guard let imageID = file["image_id"].idString else { throw ZhihuError.decoding("图片上传申请失败") }

        if file["state"].intValue == 2 {
            let token = apply["upload_token"]
            guard let accessID = token["access_id"].string, let accessKey = token["access_key"].string,
                  let securityToken = token["access_token"].string
            else { throw ZhihuError.decoding("图片上传缺少凭证") }
            try await putToOSS(jpeg, hash: hash, accessID: accessID, accessKey: accessKey, securityToken: securityToken)
            let status = URL(string: "https://api.zhihu.com/images/\(segment(imageID))/uploading_status")!
            _ = try await http.send(url: status, method: "PUT", body: Data(#"{"upload_result":"success"}"#.utf8),
                                    contentType: "application/json", options: plain)
        }

        var status = JSONValue(nil)
        for attempt in 0..<12 {
            status = try await http.getJSON(URL(string: "https://api.zhihu.com/images/\(segment(imageID))")!, options: plain)
            if status["status"].string == "success" { break }
            if attempt < 11 { try await Task.sleep(for: .milliseconds(1500)) }
        }
        // Never guess a URL: without a processed result (or at least a real src) the upload is not usable.
        guard let src = status["src"].nonEmptyString ?? status["watermark_src"].nonEmptyString ?? status["original_src"].nonEmptyString else {
            throw ZhihuError.http(0, "图片处理超时，请重试")
        }
        let watermark: Bool? = switch status["watermark"].string?.lowercased() {
        case "watermark", "true", "1": true
        case "original", "false", "0": false
        default: nil
        }
        return UploadedImage(
            url: Self.normalizedImageURL(src),
            rawWidth: width,
            rawHeight: height,
            watermark: watermark,
            watermarkURL: status["watermark_src"].nonEmptyString.map(Self.normalizedImageURL)
        )
    }

    private func putToOSS(_ data: Data, hash: String, accessID: String, accessKey: String, securityToken: String) async throws {
        let date = Self.rfc1123.string(from: Date())
        let agent = "aliyun-sdk-js/6.8.0 Chrome 99.0.4844.84 on Windows 10 64-bit"
        let stringToSign = "PUT\n\nimage/jpeg\n\(date)\nx-oss-date:\(date)\nx-oss-security-token:\(securityToken)\nx-oss-user-agent:\(agent)\n/zhihu-pics/v2-\(hash)"
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(stringToSign.utf8), using: SymmetricKey(data: Data(accessKey.utf8)))
        var options = ZhihuHTTPClient.Options()
        options.anonymous = true
        options.signed = false
        options.headers = [
            "x-oss-date": date,
            "x-oss-user-agent": agent,
            "x-oss-security-token": securityToken,
            "Authorization": "OSS \(accessID):\(Data(mac).base64EncodedString())",
        ]
        _ = try await http.send(url: URL(string: "https://zhihu-pics-upload.zhimg.com/v2-\(hash)")!, method: "PUT",
                                body: data, contentType: "image/jpeg", options: options)
    }

    private static let rfc1123: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter
    }()

    /// Absolute https URL with an extension on the last path segment (the editor expects one).
    static func normalizedImageURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("//") { s = "https:" + s }
        let parts = s.split(separator: "?", maxSplits: 1).map(String.init)
        guard let first = parts.first else { return s }
        var base = first
        if !(base.split(separator: "/").last ?? "").contains(".") { base += ".jpg" }
        return parts.count > 1 ? base + "?" + parts[1] : base
    }

    // MARK: Publishing

    /// Saves the draft (`questions/{id}/draft`) then publishes it (`content/publish`); returns the answer id.
    func publishAnswer(questionID: String, html: String, settings: AnswerSettings) async throws -> String {
        var draftOptions = ZhihuHTTPClient.Options()
        draftOptions.headers = ["Referer": "https://www.zhihu.com/question/\(questionID)/answer/"]
        try await http.post(URL(string: "https://www.zhihu.com/api/v4/questions/\(segment(questionID))/draft")!,
                            json: Self.answerDraftPayload(html: html, settings: settings), options: draftOptions)

        let traceID = "\(Int(Date().timeIntervalSince1970 * 1000)),\(UUID().uuidString.lowercased())"
        let response = try await http.post(URL(string: "https://www.zhihu.com/api/v4/content/publish")!,
                                           json: try Self.answerPublishPayload(questionID: questionID, html: html,
                                                                               settings: settings, traceID: traceID))
        do {
            return try Self.publishedID(from: response)
        } catch let error as ZhihuError {
            // Published, but the id could not be parsed: look the answer up instead of reporting a failure.
            guard response["message"].string == "success" else { throw error }
            if let id = try? await myAnswerID(questionID: questionID) { return id }
            return ""
        }
    }

    /// Body of `POST questions/{id}/draft` (the web editor's auto-save).
    static func answerDraftPayload(html: String, settings: AnswerSettings) -> [String: Any] {
        [
            "content": html,
            "draft_type": "normal",
            "delta_time": 30,
            "settings": [
                "reshipment_settings": settings.reshipmentValue,
                "comment_permission": settings.commentPermission.rawValue,
                "can_reward": false,
                "tagline": "",
                "disclaimer_status": settings.disclaimer.status,
                "disclaimer_type": settings.disclaimer.rawValue,
                "commercial_report_info": ["is_report": true],
                "push_activity": false,
                "table_of_contents_enabled": false,
                "thank_inviter_status": "close",
                "thank_inviter": "",
            ] as [String: Any],
        ]
    }

    /// `pc_business_params`: the settings again, as a JSON string inside the publish request.
    static func answerBusinessParams(_ settings: AnswerSettings) -> [String: Any] {
        [
            "reshipment_settings": settings.reshipmentValue,
            "comment_permission": settings.commentPermission.rawValue,
            "reward_setting": ["can_reward": false],
            "disclaimer_status": settings.disclaimer.status,
            "disclaimer_type": settings.disclaimer.rawValue,
            "commercial_report_info": ["is_report": false],
            "commercial_zhitask_bind_info": NSNull(),
            "is_report": false,
            "table_of_contents_enabled": false,
            "thank_inviter_status": "close",
            "thank_inviter": "",
        ]
    }

    /// Body of `POST content/publish` for an answer.
    static func answerPublishPayload(questionID: String, html: String, settings: AnswerSettings, traceID: String) throws -> [String: Any] {
        let business = try JSONSerialization.data(withJSONObject: answerBusinessParams(settings), options: [.sortedKeys])
        return [
            "action": "answer",
            "data": [
                "publish": ["traceId": traceID],
                "hybridInfo": [String: Any](),
                "draft": ["disabled": 1, "isPublished": false, "contentId": NSNull()] as [String: Any],
                "extra_info": [
                    "question_id": questionID,
                    "publisher": "pc",
                    "include": Self.publishInclude,
                    "pc_business_params": String(data: business, encoding: .utf8) ?? "{}",
                ],
                "hybrid": ["html": html],
                "reprint": ["reshipment_settings": settings.reshipmentValue],
                "commentsPermission": ["comment_permission": settings.commentPermission.rawValue],
                "appreciate": ["can_reward": false],
                "publishSwitch": ["draft_type": "normal"],
                "creationStatement": ["disclaimer_status": settings.disclaimer.status, "disclaimer_type": settings.disclaimer.rawValue],
                "commercialReportInfo": ["isReport": 0],
                "toFollower": [String: Any](),
                "contentsTables": ["table_of_contents_enabled": false],
                "thanksInvitation": ["thank_inviter_status": "close", "thank_inviter": ""],
            ] as [String: Any],
        ]
    }

    /// `{"message":"success","data":{"result":"<JSON string with publish.id>"}}`.
    static func publishedID(from response: JSONValue) throws -> String {
        guard response["message"].string == "success" else {
            if response["code"].intValue == 103003 { throw ZhihuError.decoding("你已经回答过这个问题") }
            throw ZhihuError.decoding("发布失败：\(response["message"].string ?? "未知错误")")
        }
        guard let text = response["data"]["result"].string,
              let result = try? JSONValue(data: Data(text.utf8)),
              let id = result["publish"]["id"].idString ?? result["id"].idString
        else { throw ZhihuError.decoding("已发布，但没拿到回答编号") }
        return id
    }

    private static let publishInclude = "is_visible,paid_info,paid_info_content,has_column,admin_closed_comment,reward_info,annotation_action,annotation_detail,collapse_reason,is_normal,is_sticky,collapsed_by,suggest_edit,comment_count,thanks_count,favlists_count,can_comment,content,editable_content,voteup_count,reshipment_settings,comment_permission,created_time,updated_time,review_info,relevant_info,question,excerpt,attachment,content_source,is_labeled,endorsements,reaction_instruction,ip_info,relationship.is_authorized,voting,is_thanked,is_author,is_nothelp,is_favorited;author.vip_info,kvip_info,badge[*].topics;settings.table_of_contents.enabled"
}
