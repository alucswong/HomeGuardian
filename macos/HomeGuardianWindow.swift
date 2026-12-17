import AppKit
import SwiftUI

struct WarpEndpoint: Decodable, Identifiable {
    let name: String
    let delay: Int
    let ok: Bool
    let note: String
    let recommended: Bool
    let current: Bool

    var id: String { name }

    var label: String {
        var value = name
        if recommended { value += " · 推荐" }
        if current { value += " · 当前" }
        if ok { value += " · \(delay) ms" }
        return value
    }
}

struct HomeNode: Decodable, Identifiable {
    let ip: String
    let operatorName: String?
    let ping: Int
    let recommended: Bool

    var id: String { ip }

    enum CodingKeys: String, CodingKey {
        case ip, ping, recommended
        case operatorName = "operator"
    }

    var label: String {
        var value = ip
        if let operatorName, !operatorName.isEmpty { value += " · \(operatorName)" }
        if recommended { value += " · 推荐" }
        if ping > 0 { value += " · 约 \(ping) ms" }
        return value
    }
}

struct HomeCountry: Decodable, Identifiable {
    let cc: String
    let label: String
    let count: Int
    let nodes: [HomeNode]

    var id: String { cc }
    var pickerLabel: String { "\(label)（\(count)）" }
}

struct HomePreload: Decodable {
    let loading: Bool
    let updatedAt: String?
    let countries: [HomeCountry]
}

struct GuardianStatus: Decodable {
    let warpOn: Bool?
    let warpStarting: Bool?
    let warpPct: Int?
    let warpPhase: String?
    let warpError: String?
    let warpExitIP: String?
    let warpFront: String?
    let warpResults: [String]?
    let endpointInfo: String?
    let masqueReg: String?
    let psiphonNote: String?
    let endpointRank: [WarpEndpoint]?
    let manualEndpoint: String?
    let homePreload: HomePreload?
    let country: String?
    let preferredHomeIP: String?
    let homeOn: Bool?
    let homeStarting: Bool?
    let homePct: Int?
    let homePhase: String?
    let lastError: String?
    let currentHome: String?
    let currentIP: String?
    let exitIP: String?
    let takeoverMode: String?
    let modeStatus: String?
    let routeMode: String?
    let firstRun: Bool?
    let canHome: Bool?
    let version: String?
    let zeroLog: Bool?
}

private struct APIResponse: Decodable {
    let ok: Bool?
    let error: String?
    let disclaimer: String?
    let note: String?
}

@MainActor
final class GuardianModel: ObservableObject {
    @Published var status = GuardianStatus(
        warpOn: false, warpStarting: false, warpPct: 0, warpPhase: nil, warpError: nil, warpExitIP: nil,
        warpFront: nil,
        warpResults: [], endpointInfo: nil, masqueReg: nil, psiphonNote: nil,
        endpointRank: [], manualEndpoint: nil, homePreload: nil, country: "JP", preferredHomeIP: nil,
        homeOn: false, homeStarting: false, homePct: 0, homePhase: nil, lastError: nil,
        currentHome: nil, currentIP: nil, exitIP: nil, takeoverMode: "sysproxy",
        modeStatus: nil, routeMode: "smart", firstRun: true, canHome: false,
        version: nil, zeroLog: true
    )
    @Published var agreedToDisclaimer = false
    @Published var alertMessage: String?
    @Published var connectionError: String?
    @Published var isBusy = false
    @Published var selectedWarpEndpoint = ""
    @Published var selectedHomeCountry = "JP"
    @Published var selectedHomeIP = ""

    private let baseURL: URL
    private let session: URLSession
    private var initializedSelections = false

    init(baseURL: URL) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)
    }

    func pollStatus() async {
        while !Task.isCancelled {
            do {
                let data = try await request(path: "/api/guardian/status")
                status = try JSONDecoder().decode(GuardianStatus.self, from: data)
                if !initializedSelections {
                    selectedWarpEndpoint = status.manualEndpoint ?? status.warpFront ?? ""
                    selectedHomeCountry = status.country ?? "JP"
                    selectedHomeIP = status.preferredHomeIP ?? ""
                    initializedSelections = true
                }
                connectionError = nil
            } catch {
                connectionError = "无法连接本机服务：\(error.localizedDescription)"
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func agreeToDisclaimer() {
        Task { await perform(path: "/api/guardian/disclaimer", message: nil) {
            self.agreedToDisclaimer = true
        }}
    }

    func toggleWarp() {
        guard agreedToDisclaimer else { return }
        let path = status.warpOn == true || status.warpStarting == true
            ? "/api/guardian/warp/stop"
            : "/api/guardian/warp/start"
        Task { await perform(path: path) }
    }

    func toggleHome() {
        guard agreedToDisclaimer else { return }
        let path = status.homeOn == true || status.homeStarting == true
            ? "/api/guardian/home/stop"
            : homeStartPath()
        Task { await perform(path: path) }
    }

    func selectWarpEndpoint(_ name: String) {
        guard !name.isEmpty else { return }
        selectedWarpEndpoint = name
        Task { await perform(path: "/api/guardian/warp/select", body: ["name": name]) }
    }

    func setTakeoverMode(_ mode: String) {
        Task {
            await perform(path: "/api/guardian/mode", body: ["mode": mode])
        }
    }

    func setRouteMode(_ mode: String) {
        Task {
            await perform(path: "/api/guardian/route", body: ["mode": mode])
        }
    }

    func setZeroLog(_ enabled: Bool) {
        Task {
            await perform(path: "/api/guardian/privacy", body: ["zeroLog": enabled])
        }
    }

    func registerAccount() {
        Task {
            await perform(path: "/api/guardian/accounts/register", body: ["name": "Mac"]) {
                self.alertMessage = "WARP 账户已注册并保存。正在检查连接状态。"
            }
        }
    }

    func recoverNetwork() {
        Task { await perform(path: "/api/guardian/recover") }
    }

    func refreshEndpoints() {
        Task { await perform(path: "/api/guardian/warp/refresh") }
    }

    func refreshHomeNodes() {
        Task { await perform(path: "/api/guardian/home/refresh") }
    }

    func copyDiagnosticReport() {
        Task {
            do {
                let data = try await request(path: "/api/guardian/bug-report")
                guard let report = String(data: data, encoding: .utf8), !report.isEmpty else {
                    throw NativeAPIError.invalidResponse
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report, forType: .string)
                alertMessage = "已复制脱敏诊断报告。报告不含密钥或订阅链接，可粘贴给技术支持。"
            } catch {
                alertMessage = "生成诊断报告失败：\(error.localizedDescription)"
            }
        }
    }

    private func perform(
        path: String,
        body: [String: Any]? = nil,
        message: String? = nil,
        onSuccess: (() -> Void)? = nil
    ) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let data = try await request(path: path, method: "POST", body: body)
            let response = try JSONDecoder().decode(APIResponse.self, from: data)
            if let error = response.error {
                alertMessage = error
                return
            }
            if path == "/api/guardian/disclaimer" {
                agreedToDisclaimer = true
            }
            onSuccess?()
            if let note = response.note, !note.isEmpty, message == nil {
                alertMessage = note
            } else if let message {
                alertMessage = message
            }
            let statusData = try await request(path: "/api/guardian/status")
            status = try JSONDecoder().decode(GuardianStatus.self, from: statusData)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func request(
        path: String,
        method: String = "GET",
        body: [String: Any]? = nil
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw NativeAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw NativeAPIError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? "无错误详情"
            throw NativeAPIError.httpFailure(response.statusCode, detail)
        }
        return data
    }

    private func homeStartPath() -> String {
        var components = URLComponents(url: baseURL.appendingPathComponent("api/guardian/home/start"),
                                       resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "cc", value: selectedHomeCountry)]
        if !selectedHomeIP.isEmpty {
            items.append(URLQueryItem(name: "node", value: selectedHomeIP))
        }
        components?.queryItems = items
        return components?.url?.absoluteString ?? "/api/guardian/home/start?cc=JP"
    }
}

private enum NativeAPIError: LocalizedError {
    case invalidURL
    case invalidResponse
    case httpFailure(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "本机服务地址无效"
        case .invalidResponse:
            return "本机服务返回了无效响应"
        case let .httpFailure(code, detail):
            return "本机服务错误（HTTP \(code)）：\(detail)"
        }
    }
}

@main
struct HomeGuardianWindowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: GuardianModel

    init() {
        let address = CommandLine.arguments.dropFirst().first ?? "http://127.0.0.1:8767/"
        let baseURL = URL(string: address) ?? URL(string: "http://127.0.0.1:8767/")!
        _model = StateObject(wrappedValue: GuardianModel(baseURL: baseURL))
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 640)
                .task { await model.pollStatus() }
                .alert("住宅守护", isPresented: Binding(
                    get: { model.alertMessage != nil },
                    set: { if !$0 { model.alertMessage = nil } }
                )) {
                    Button("好") { model.alertMessage = nil }
                } message: {
                    Text(model.alertMessage ?? "")
                }
                .confirmationDialog("免责声明", isPresented: Binding(
                    get: { !model.agreedToDisclaimer },
                    set: { _ in }
                ), titleVisibility: .visible) {
                    Button("同意并继续") { model.agreeToDisclaimer() }
                    Button("退出", role: .cancel) { NSApplication.shared.terminate(nil) }
                } message: {
                    Text("仅供交流学习与技术研究使用，请遵守所在国家和地区法律法规。下载后请在 24 小时内删除，不得用于任何违法用途。使用者自行承担一切后果，作者不承担任何责任。")
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

private struct MainView: View {
    @EnvironmentObject private var model: GuardianModel
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            dashboard
                .tabItem { Label("连接", systemImage: "point.3.connected.trianglepath.dotted") }
                .tag(0)
            settings
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(1)
        }
        .padding(22)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("住宅守护")
                            .font(.largeTitle.bold())
                        Text("原生 macOS 客户端 · \(model.status.version ?? "v61.8")")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.isBusy {
                        ProgressView().controlSize(.small)
                    }
                }

                if let connectionError = model.connectionError {
                    Label(connectionError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                }

                connectionCard(
                    title: "连接 ① · WARP",
                    subtitle: model.status.warpOn == true ? "已连接" :
                        model.status.warpStarting == true ? (model.status.warpPhase ?? "正在连接…") : "未连接",
                    detail: model.status.warpOn == true
                        ? "出口 IP：\(model.status.warpExitIP ?? "检测中")"
                        : (model.status.warpPhase ?? "Cloudflare MASQUE 加密隧道"),
                    progress: model.status.warpStarting == true ? model.status.warpPct : nil,
                    connected: model.status.warpOn == true,
                    icon: "globe.americas.fill",
                    actionTitle: model.status.warpOn == true || model.status.warpStarting == true ? "断开" : "连接",
                    action: model.toggleWarp
                )
                HStack(spacing: 12) {
                    Picker("WARP 节点", selection: Binding(
                        get: { model.selectedWarpEndpoint },
                        set: { model.selectWarpEndpoint($0) }
                    )) {
                        ForEach(model.status.endpointRank ?? []) { endpoint in
                            Text(endpoint.label).tag(endpoint.name)
                        }
                    }
                    .disabled(model.status.warpStarting == true || model.status.endpointRank?.isEmpty != false)
                    Button("刷新节点", action: model.refreshEndpoints)
                        .disabled(model.isBusy || model.status.warpStarting == true)
                }
                .padding(.horizontal, 8)
                Text(model.status.warpOn == true
                     ? "切换会立即测试所选端点；失败时会保留原端点。"
                     : "连接时优先使用所选端点。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                connectionCard(
                    title: "连接 ② · 住宅守护",
                    subtitle: model.status.homeOn == true ? "已连接" :
                        model.status.homeStarting == true ? (model.status.homePhase ?? "正在连接…") : "未连接",
                    detail: model.status.homeOn == true
                        ? "\(model.status.currentHome ?? "住宅出口") · IP \(model.status.currentIP ?? "检测中")"
                        : "通过家宽节点转发，可与 WARP 链式使用",
                    progress: model.status.homeStarting == true ? model.status.homePct : nil,
                    connected: model.status.homeOn == true,
                    icon: "house.fill",
                    actionTitle: model.status.homeOn == true || model.status.homeStarting == true ? "断开" : "连接",
                    action: model.toggleHome
                )
                .disabled(model.status.canHome == false && model.status.warpOn != true)
                let homeCountries = model.status.homePreload?.countries ?? []
                let selectedCountry = homeCountries.first { $0.cc == model.selectedHomeCountry }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("住宅国家", selection: $model.selectedHomeCountry) {
                            ForEach(homeCountries) { country in
                                Text(country.pickerLabel).tag(country.cc)
                            }
                        }
                        .disabled(model.status.homeOn == true || model.status.homeStarting == true)
                        .onChange(of: model.selectedHomeCountry) { _ in
                            model.selectedHomeIP = ""
                        }
                        Picker("住宅节点", selection: $model.selectedHomeIP) {
                            Text("自动选择最快").tag("")
                            ForEach(selectedCountry?.nodes ?? []) { node in
                                Text(node.label).tag(node.ip)
                            }
                        }
                        .disabled(model.status.homeOn == true || model.status.homeStarting == true)
                        Button("刷新节点", action: model.refreshHomeNodes)
                            .disabled(model.isBusy || model.status.homeStarting == true)
                    }
                    Text(model.status.homeOn == true
                         ? "住宅连接已锁定当前节点；断开后可选择其他国家或节点。"
                         : (model.selectedHomeIP.isEmpty
                            ? "将自动选择该国家的可用节点；也可指定节点后再连接。"
                            : "下次连接将优先拨号：\(model.selectedHomeIP)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)

                if model.status.firstRun == true {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("需要先注册 WARP 账户", systemImage: "person.crop.circle.badge.plus")
                            .font(.headline)
                        Text("账户密钥保存在本机。注册后会自动验证连接。")
                            .foregroundStyle(.secondary)
                        Button("注册新 WARP 账户", action: model.registerAccount)
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }

                let errors = [model.status.warpError, model.status.lastError]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .reduce(into: [String]()) { result, error in
                        if !result.contains(error) { result.append(error) }
                    }
                if !errors.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(errors, id: \.self) { error in
                            Label(error, systemImage: "exclamationmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                        if let note = model.status.psiphonNote, !note.isEmpty {
                            Text(note)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        DisclosureGroup("端点与网络诊断") {
                            VStack(alignment: .leading, spacing: 8) {
                                if let account = model.status.masqueReg, !account.isEmpty {
                                    Text("MASQUE 状态：\(account)")
                                }
                                if let info = model.status.endpointInfo, !info.isEmpty {
                                    Text(info)
                                }
                                ForEach(Array((model.status.warpResults ?? []).enumerated()), id: \.offset) { item in
                                    Text(item.element)
                                        .font(.caption.monospaced())
                                        .textSelection(.enabled)
                                }
                                HStack {
                                    Button("刷新端点列表", action: model.refreshEndpoints)
                                    Button("复制脱敏诊断报告", action: model.copyDiagnosticReport)
                                }
                                .buttonStyle(.bordered)
                                Text("Psiphon 是未配置的可选备用通道；它缺少官方凭据不是 WARP 失败的原因。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 8)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("接管状态", systemImage: "switch.2")
                        .font(.headline)
                    Text(model.status.modeStatus ?? "系统代理将在连接成功后生效")
                        .foregroundStyle(.secondary)
                    if let note = model.status.modeStatus, note.contains("失败") {
                        Button("恢复网络", action: model.recoverNetwork)
                            .buttonStyle(.bordered)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                Spacer(minLength: 4)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func connectionCard(
        title: String,
        subtitle: String,
        detail: String,
        progress: Int?,
        connected: Bool,
        icon: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(connected ? .green : .accentColor)
                    .frame(width: 42, height: 42)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(subtitle)
                        .foregroundStyle(connected ? .green : .secondary)
                }
                Spacer()
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy || !model.agreedToDisclaimer)
            }
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let progress {
                ProgressView(value: Double(progress), total: 100)
                Text("\(progress)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }

    private var settings: some View {
        Form {
            Section("流量接管") {
                Picker("模式", selection: Binding(
                    get: { model.status.takeoverMode ?? "sysproxy" },
                    set: { model.setTakeoverMode($0) }
                )) {
                    Text("系统代理").tag("sysproxy")
                    Text("虚拟网卡（TUN）").tag("tun")
                    Text("仅代理端口").tag("port")
                }
                Text(model.status.modeStatus ?? "连接成功后生效")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("分流") {
                Picker("路由模式", selection: Binding(
                    get: { model.status.routeMode ?? "smart" },
                    set: { model.setRouteMode($0) }
                )) {
                    Text("智能分流").tag("smart")
                    Text("全局代理").tag("global")
                    Text("全局直连").tag("direct")
                }
            }

            Section("隐私与诊断") {
                Toggle("本机零日志", isOn: Binding(
                    get: { model.status.zeroLog ?? true },
                    set: { model.setZeroLog($0) }
                ))
                Text("开启后不写入内核日志文件，日志只保存在内存中。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("恢复网络（关闭接管）", role: .destructive, action: model.recoverNetwork)
                    .disabled(model.isBusy)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
