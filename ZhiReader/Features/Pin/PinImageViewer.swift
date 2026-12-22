import SwiftUI

/// Full-screen pager for a 想法's pictures. A thin wrapper over the reader's viewer, so pins get the
/// same cached loading, bounded pan / zoom reset per page, save / share and drag-down-to-dismiss.
struct PinImageViewer: View {
    let urls: [URL]
    let index: Int

    var body: some View {
        ReaderImageViewer(images: urls.map { ReaderImage(url: $0, width: nil, height: nil, caption: nil) }, index: index)
    }
}
