import SwiftUI
import UIKit

struct SubscriptionHub: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var adding = false
    @State private var address = ""
    @State private var deleting: Feed?
    private var filtered: [Feed] {
        model.book.feeds.filter { feed in
            query.isEmpty || feed.name.localizedCaseInsensitiveContains(query) ||
            feed.url.localizedCaseInsensitiveContains(query) ||
            model.book.entries.contains { $0.owners.contains(feed.id) && $0.source.name.localizedCaseInsensitiveContains(query) }
        }
    }
    var body: some View {
        List {
            Section {
                HStack {
                    Button { address = ""; adding = true } label: { Label("添加订阅",systemImage:"plus.circle.fill") }
                    Spacer()
                    Button { Task { await model.refreshFeeds(Set(model.book.feeds.map(\.id))) } } label: {
                        Label("全部同步",systemImage:"arrow.clockwise")
                    }.disabled(model.book.feeds.isEmpty)
                }.buttonStyle(.borderless).disabled(!model.syncing.isEmpty)
                if !model.syncing.isEmpty { ProgressView("正在同步，剩余 \(model.syncing.count) 个订阅") }
                NavigationLink { SourceManager(feedID:nil) } label: {
                    Label("全部点播源 · \(model.sources.count)",systemImage:"square.stack.3d.up")
                }
            }
            if filtered.isEmpty {
                Text(model.book.feeds.isEmpty ? "还没有订阅。添加 JSON 网址后即可同步片源。" : "没有符合条件的订阅").foregroundStyle(.secondary)
            }
            ForEach(filtered) { feed in
                Section {
                    FeedCard(feed:feed)
                    NavigationLink { SourceManager(feedID:feed.id) } label: {
                        LabeledContent("管理片源",value:"\(model.book.entries.filter { $0.owners.contains(feed.id) }.count) 个")
                    }
                    HStack {
                        Button { Task { await model.refreshFeeds([feed.id]) } } label: {
                            Label(feed.error == nil ? "同步" : "重试",systemImage:"arrow.clockwise")
                        }
                        Spacer()
                        Button(role:.destructive) { deleting = feed } label: { Label("删除订阅",systemImage:"trash") }
                    }.buttonStyle(.borderless).disabled(!model.syncing.isEmpty)
                }
            }
        }
        .navigationTitle("订阅管理")
        .searchable(text:$query,prompt:"订阅名称、网址或片源名")
        .sheet(item:$deleting) { feed in DeleteFeed(feed:feed) }
        .sheet(isPresented:$adding) {
            NavigationStack {
                Form {
                    Section("订阅网址") {
                        TextField("https://…",text:$address,axis:.vertical)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Text("通过当前 LibreTV 服务器同步。已有地址会更新原订阅，保留停用和移除选择。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.navigationTitle("添加订阅").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { adding = false } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("添加并同步") {
                            let value = address
                            adding = false
                            query = ""
                            Task { await model.importSubscription(value) }
                        }.disabled(SourceBook.canonical(address).isEmpty)
                    }
                }
            }.presentationDetents([.medium,.large])
        }
    }
}

private struct FeedCard: View {
    @EnvironmentObject var model: AppModel
    let feed: Feed
    @State private var copied = false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle(isOn:Binding(get:{ feed.enabled },set:{ value in
                if let i = model.book.feeds.firstIndex(where:{ $0.id == feed.id }) { model.book.feeds[i].enabled = value }
            })) {
                VStack(alignment:.leading) {
                    Text(feed.name).font(.headline)
                    Text(feed.enabled ? "已启用" : "已停用").font(.caption).foregroundColor(feed.enabled ? .mint : .secondary)
                }
            }
            HStack {
                Text(feed.url).textSelection(.enabled).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { UIPasteboard.general.string = feed.url; copied = true } label: {
                    Image(systemName:copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.borderless).accessibilityLabel(copied ? "已复制" : "复制订阅地址")
            }
            if model.syncing.contains(feed.id) { ProgressView("正在同步") }
            if let error = feed.error { Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
            if let date = feed.synced {
                Text("最近同步 \(date.formatted(date:.abbreviated,time:.shortened))")
            } else { Text("尚未成功同步") }
            if feed.legacy {
                Text("旧版未记录归属。同步后可核对匹配项。若地址已失效，请在全部点播源中筛选旧版记录。").foregroundStyle(.orange)
            }
        }.font(.footnote).padding(.vertical,5)
    }
}

private struct DeleteFeed: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    let feed: Feed
    @State private var selected = Set<String>()
    @State private var confirm = false
    private var linked: [SourceEntry] { model.book.entries.filter { $0.owners.contains(feed.id) } }
    private var candidates: [SourceEntry] { linked.filter { !$0.server && !$0.manual && $0.owners.count == 1 } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(feed.name).font(.headline)
                    Text("关联 \(linked.count) 个，受其他来源保护 \(linked.count - candidates.count) 个。未勾选的独立片源将保留在本地。")
                    if feed.legacy { Text("旧版匹配仅代表网址相同，请核对后手动勾选。").foregroundStyle(.orange) }
                }
                if !candidates.isEmpty {
                    Section("同时移除的片源") {
                        Button("选择全部明确归属的片源") { selected = Set(candidates.filter { !$0.legacy }.map(\.id)) }
                        Button("清空选择") { selected.removeAll() }
                        ForEach(candidates) { item in
                            SelectionRow(item:item,selected:$selected)
                        }
                    }
                }
            }
            .navigationTitle("删除订阅").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
            .safeAreaInset(edge:.bottom) {
                Button(role:.destructive) { confirm = true } label: {
                    Text(selected.isEmpty ? "仅删除订阅" : "删除订阅和 \(selected.count) 个片源").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).tint(.red).padding().background(.regularMaterial)
            }
            .alert("确认删除“\(feed.name)”？",isPresented:$confirm) {
                Button("删除",role:.destructive) { model.book.delete(feed.id,selecting:selected); dismiss() }
                Button("取消",role:.cancel) {}
            } message: { Text("移除 \(selected.count) 个片源，保留 \(linked.count - selected.count) 个。收藏和观看记录不变。") }
        }
    }
}

private struct SourceLabel: View {
    let item: SourceEntry
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Text(item.source.name).font(.headline)
            Text(item.source.url).lineLimit(2).font(.caption).foregroundStyle(.secondary)
            if item.legacy { Text("旧版 · 归属待确认").foregroundStyle(.orange) }
            if item.manual { Text("本地保留") }
            if item.server { Text("服务器默认") }
            if !item.owners.isEmpty { Text("关联 \(item.owners.count) 个订阅") }
            if item.source.isAdult == true { Text("已过滤") }
        }.font(.caption)
    }
}

private struct SelectionRow: View {
    let item: SourceEntry
    @Binding var selected:Set<String>
    var body: some View {
        Button {
            if !selected.insert(item.id).inserted { selected.remove(item.id) }
        } label: {
            HStack {
                Image(systemName:selected.contains(item.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(.cyan)
                SourceLabel(item:item)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(selected.contains(item.id) ? "已选" : "未选")
    }
}

struct SourceManager: View {
    @EnvironmentObject var model: AppModel
    let feedID: UUID?
    @State private var query = ""
    @State private var legacyOnly = false
    @State private var selecting = false
    @State private var selected = Set<String>()
    @State private var confirm = false
    private var feed: Feed? { model.book.feeds.first { $0.id == feedID } }
    private var rows: [SourceEntry] {
        model.book.entries.filter { item in
            item.visible && (feedID.map { item.owners.contains($0) } ?? true) &&
            (!legacyOnly || item.legacy) && (query.isEmpty || item.source.name.localizedCaseInsensitiveContains(query) ||
            item.source.url.localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        let items = rows
        let enabled = model.book.enabled
        List {
            Section {
                Toggle("仅看旧版待确认片源",isOn:$legacyOnly)
                Text(feedID == nil ? "这里的开关和移除操作影响所有来源。移除后不会随同步恢复，可手动添加 API。" : "开关控制该片源在全局的启用状态。移除仅解除此订阅关联，旧版、手动和共享片源会保留。")
                    .font(.footnote).foregroundStyle(.secondary)
                if selecting {
                    Button("选择当前结果（\(items.count)）") { selected = Set(items.map(\.id)) }
                    Button("取消选择") { selected.removeAll() }
                }
            }
            if items.isEmpty { Text("暂无匹配片源").foregroundStyle(.secondary) }
            ForEach(items) { item in
                if selecting {
                    SelectionRow(item:item,selected:$selected)
                } else {
                    Toggle(isOn:Binding(get:{ item.source.active && item.available(enabled) },set:{ value in
                        if let i = model.book.entries.firstIndex(where:{ $0.id == item.id }) {
                            model.book.entries[i].source.enabled = value
                        }
                    })) { SourceLabel(item:item) }
                    .disabled(item.source.isAdult == true || !item.available(enabled))
                    .swipeActions(allowsFullSwipe:false) {
                        Button("移除",role:.destructive) { selected = [item.id]; confirm = true }
                    }
                }
            }
        }
        .navigationTitle(feed?.name ?? "全部点播源")
        .searchable(text:$query,prompt:"片源名称或 API 地址")
        .onChange(of:query) { _ in selected.removeAll() }
        .onChange(of:legacyOnly) { _ in selected.removeAll() }
        .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button(selecting ? "完成" : "批量管理") { selecting.toggle(); selected.removeAll() }
            }
        }
        .safeAreaInset(edge:.bottom) {
            if selecting {
                Button("移除已选 \(selected.count) 个",role:.destructive) { confirm = true }
                    .disabled(selected.isEmpty).buttonStyle(.bordered).padding().frame(maxWidth:.infinity).background(.regularMaterial)
            }
        }
        .alert("确认移除 \(selected.count) 个片源？",isPresented:$confirm) {
            Button("移除",role:.destructive) {
                if feedID == nil || feed != nil { model.book.remove(selected,from:feed) }
                selected.removeAll()
                selecting = false
            }
            Button("取消",role:.cancel) {}
        } message: { Text(feedID == nil ? "将从全部来源移除，后续同步也会跳过。收藏与历史不变。" : "仅解除本订阅关联。后续同步会跳过这些片源。") }
    }
}
