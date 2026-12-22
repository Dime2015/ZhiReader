import SwiftUI

/// The row pinned above the keyboard (or a panel): A · 图片 · + · 撤销 · 重做 · 设置.
struct AnswerEditorToolbar: View {
    var controller: AnswerEditorController
    var imagesDisabled: Bool
    var onPickImages: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item("格式", selected: controller.panel == .format) { controller.toggle(.format) } label: {
                Text("A").font(.system(size: 19, weight: .semibold))
            }
            Menu {
                Button { onPickImages() } label: { Label("上传图片", systemImage: "photo.on.rectangle") }
            } label: {
                icon("photo")
                    .foregroundStyle(imagesDisabled ? Palette.secondary.opacity(0.4) : Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(imagesDisabled)
            .accessibilityLabel("图片")
            item("插入", selected: controller.panel == .insert) { controller.toggle(.insert) } label: {
                icon("plus.circle")
            }
            item("撤销", enabled: controller.canUndo) { controller.undo() } label: {
                icon("arrow.uturn.backward")
            }
            item("重做", enabled: controller.canRedo) { controller.redo() } label: {
                icon("arrow.uturn.forward")
            }
            item("设置", selected: controller.panel == .settings) { controller.toggle(.settings) } label: {
                icon("gearshape")
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 44)
        .background {
            Palette.background
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 17, weight: .regular))
    }

    private func item<Label: View>(_ title: String, selected: Bool = false, enabled: Bool = true,
                                   action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(selected ? Palette.blue : enabled ? Palette.ink : Palette.secondary.opacity(0.4))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Content of the panel shown in the keyboard's place.
struct AnswerEditorPanelView: View {
    var panel: AnswerEditorPanel
    var controller: AnswerEditorController

    var body: some View {
        Group {
            switch panel {
            case .format: AnswerFormatPanel(controller: controller)
            case .insert: AnswerInsertPanel(controller: controller)
            case .settings: AnswerSettingsPanel(controller: controller)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.groupedBackground)
    }
}

private struct AnswerFormatPanel: View {
    var controller: AnswerEditorController

    var body: some View {
        let block = controller.activeBlock
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("标题", "textformat.size", active: block == .heading) { controller.toggleBlock(.heading) }
            tile("加粗", "bold", active: controller.isBoldActive) { controller.toggleBold() }
            tile("引用", "text.quote", active: block == .quote) { controller.toggleBlock(.quote) }
            tile("分割线", "minus", active: false) { controller.insertRule() }
            tile("有序列表", "list.number", active: block == .ordered) { controller.toggleBlock(.ordered) }
            tile("无序列表", "list.bullet", active: block == .unordered) { controller.toggleBlock(.unordered) }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 14)
    }

    private func tile(_ title: String, _ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                Text(title).font(Typo.sans(14, weight: active ? .semibold : .regular))
            }
            .foregroundStyle(active ? Palette.blueText : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(active ? Palette.blueTint : Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(active ? Palette.blue.opacity(0.35) : Palette.hairline, lineWidth: 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct AnswerInsertPanel: View {
    var controller: AnswerEditorController

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
            tile("添加链接", "link") { controller.onRequestLink?(controller.beginExternalInput()) }
            tile("提到", "at") {
                _ = controller.beginExternalInput()
                controller.onRequestMention?()
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 18)
    }

    private func tile(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 54, height: 54)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(title)
                    .font(Typo.sans(12))
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AnswerSettingsPanel: View {
    @Bindable var controller: AnswerEditorController

    var body: some View {
        VStack(spacing: 0) {
            row("评论权限") {
                Menu {
                    Picker("评论权限", selection: $controller.settings.commentPermission) {
                        ForEach(AnswerSettings.CommentPermission.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    menuLabel(controller.settings.commentPermission.label)
                }
            }
            divider
            row("禁止转载") {
                Toggle("禁止转载", isOn: $controller.settings.forbidReshipment)
                    .labelsHidden()
                    .tint(Palette.blue)
            }
            divider
            row("创作声明") {
                Menu {
                    Picker("创作声明", selection: $controller.settings.disclaimer) {
                        ForEach(AnswerSettings.Disclaimer.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    menuLabel(controller.settings.disclaimer.label)
                }
            }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 14)
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, 14)
    }

    private func row<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(title).font(Typo.sans(15)).foregroundStyle(Palette.ink)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
    }

    private func menuLabel(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text).font(Typo.sans(14))
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(Palette.secondary)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
