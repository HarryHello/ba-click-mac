import Foundation

/// Minimal in-app i18n (no bundle resources needed with the raw-swiftc build).
/// Resolves the UI language from `language` (.system follows macOS: zh* ->
/// Chinese, ja -> Japanese, everything else -> English); the panel's language
/// selector persists an explicit override in settings.json.
enum L10n {
    enum Language: String, CaseIterable {
        case system = "auto"
        case zh = "zh"
        case en = "en"
        case ja = "ja"
    }

    /// Active override; .system until the app applies the settings value.
    static var language: Language = .system

    /// Detect system language (Chinese variants => zh, Japanese => ja,
    /// otherwise en).
    static let isChinese: Bool = {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return code.hasPrefix("zh")
    }()

    /// The language actually used for rendering strings.
    static func resolved() -> Language {
        switch language {
        case .system:
            let code = Locale.current.language.languageCode?.identifier ?? "en"
            if code.hasPrefix("zh") { return .zh }
            if code == "ja" { return .ja }
            return .en
        case let explicit:
            return explicit
        }
    }

    /// Keyed strings: Chinese + English for every user-facing string.
    static let strings: [String: (zh: String, en: String)] = [
        // Panel title
        "panelTitle": ("BA Click 设置", "BA Click Settings"),

        // Toggles
        "enableEffects": ("启用效果", "Enable Effects"),
        "launchAtLogin": ("开机自启", "Launch at Login"),
        "trailAlwaysVisible": ("始终显示尾迹", "Always Show Trail"),
        "trailHelp": (
            "关闭后，仅在按下鼠标按钮并拖动时才有尾迹",
            "When off, the trail only appears while holding a mouse button and dragging"
        ),
        "rightClickEffect": ("右键点击效果", "Right-Click Effect"),
        "middleClickEffect": ("中键点击效果", "Middle-Click Effect"),
        "powerConnectedOnly": ("仅接通电源时启用", "Only When Plugged In"),
        "powerConnectedOnlyHelp": (
            "使用电池时自动关闭全部特效，把消耗降到最低",
            "Pause all effects while on battery power to keep the drain near zero"
        ),

        "colorWheel": ("色轮", "Wheel"),
        "themeColor": ("主题色", "Theme Color"),
        "classicBlue": ("恢复默认蓝色", "Restore Classic Blue"),
        "automaticPointerColors": ("为其他光标自动配色", "Auto-color Other Pointers"),
        "automaticPointerColorsHelp": (
            "按出现顺序为其他光标分配颜色。右侧预览前四种颜色。",
            "Assign colors in order of first use. The dots preview the first four colors."
        ),
        "tintedRings": ("增强光环色彩", "Stronger Ring Color"),

        "pointerSettings": ("多光标设置", "Pointers"),
        "pointerColors": ("光标配色", "Pointer Colors"),
        "pointerRules": ("应用规则", "App Rules"),
        "pointerRuleHelp": ("仅列出本次发送过鼠标事件的应用和已保存的规则。固定色不受自动配色开关影响。", "Apps appear when they send mouse events or have a saved rule. Fixed colors work even with auto-color off."),
        "noPointerApps": ("暂未检测到其他光标。\n让其他应用移动或点击鼠标后再看这里。", "No other pointers detected yet.\nTry a move or click from another app."),
        "pointerColorHelp": ("按光标首次出现的顺序配色。点击色值自定义，点复原箭头可重新跟随主题。", "Colors follow the order pointers appear. Click a color to edit it. Reset to follow the theme again."),
        "addPointerColor": ("添加下一种颜色", "Add Next Color"),
        "pointerNumber": ("其他光标 %d", "Extra Pointer %d"),
        "customColor": ("自定义", "Custom"),
        "followTheme": ("跟随主题", "From Theme"),
        "savedRule": ("已保存", "Saved"),
        "seenThisRun": ("本次已检测", "Detected"),
        "ruleAuto": ("自动", "Auto"),
        "rulePrimary": ("主光标", "Primary"),
        "ruleFixed": ("固定色", "Fixed"),

        // Sliders
        "trailThickness": ("尾迹粗细", "Trail Thickness"),
        "trailGlow": ("尾迹辉光亮度", "Trail Glow Brightness"),
        "clickSize": ("点击效果大小", "Click Effect Size"),
        "clickBrightness": ("点击效果亮度", "Click Brightness"),
        // 不透明度: higher value = more opaque (matches the 0...1 slider logic).
        "clickDiskOpacity": ("点击圆盘不透明度", "Click Disk Opacity"),
        "triangleOpacity": ("三角粒子不透明度", "Triangle Opacity"),
        "refreshRate": ("效果刷新率", "Refresh Rate"),

        // Menu bar
        "openPanel": ("打开管理面板", "Open Management Panel"),
        "quit": ("退出 BA Click", "Quit BA Click"),
        "disableEffects": ("停用特效", "Disable Effects"),

        // Panel: reset to defaults
        "resetToDefaults": ("恢复默认设置", "Reset to Defaults"),
        "resetConfirm": ("确定要把全部特效参数恢复为默认值吗?", "Reset ALL effect settings to their defaults?"),
        "cancel": ("取消", "Cancel"),

        // Updates + GitHub
        "checkForUpdates": ("检查更新", "Check for Updates"),
        "openGitHub": ("GitHub 仓库", "GitHub Repo"),
        "checkingUpdates": ("正在检查更新…", "Checking for updates…"),
        "upToDate": ("%@ 已是最新版本", "%@ — You're up to date"),
        "updateAvailable": ("发现新版本", "Update available"),
        "autoUpdateCheck": ("自动检测更新", "Check for Updates Automatically"),
        "autoUpdateCheckHelp": (
            "每次启动软件和打开面板时检查一次",
            "Checks once at launch and each time the panel opens"
        ),
        "updateNow": ("立即更新", "Update Now"),
        "downloadingUpdate": ("正在下载更新", "Downloading update"),
        "installingUpdate": ("正在更新，即将重启…", "Updating, restarting…"),
        "updateCheckFailed": ("检查更新失败", "Update check failed"),
        "updateNotPossible": ("无法自动更新，已打开 GitHub Releases", "Auto-update unavailable — opened GitHub Releases"),
        "updateDownloadFailed": ("更新下载失败，已打开 GitHub Releases", "Download failed — opened GitHub Releases"),
        "updateMountFailed": ("更新安装失败，已打开 GitHub Releases", "Install failed — opened GitHub Releases"),
        "homebrewUpdate": (
            "本副本由 Homebrew 安装，请在终端运行 brew upgrade --cask ba-click",
            "Installed via Homebrew — run `brew upgrade --cask ba-click` in Terminal"
        ),
        "clickCountEnabled": ("点击统计", "Click Statistics"),
        "clickCountLabel": ("已点击 %d 次", "Clicked %d times"),
        "language": ("语言", "Language"),
        "forceTopmost": ("强制置顶", "Force Topmost"),
        "forceTopmostHelp": (
            "使用系统私有接口将特效置于一切元素之上（Dock、菜单、启动器，甚至锁屏）；关闭时会短暂重建特效窗口",
            "Uses a private system API to render the effects above EVERYTHING (Dock, menus, launchers, even the lock screen); toggling off briefly rebuilds the overlays"
        ),
    ]

    /// Japanese strings; a key missing here falls back to English. Kept
    /// separate from `strings` so the zh/en table and its tests stay put.
    static let ja: [String: String] = [
        "panelTitle": "BA Click 設定",
        "enableEffects": "エフェクトを有効にする",
        "disableEffects": "エフェクトを無効にする",
        "launchAtLogin": "ログイン時に起動",
        "upToDate": "v%@ は最新です",
        "updateAvailable": "新しいバージョンがあります",
        "autoUpdateCheck": "アップデートを自動確認",
        "autoUpdateCheckHelp": "起動時とパネルを開いたときに確認します",
        "updateNow": "今すぐアップデート",
        "downloadingUpdate": "アップデートをダウンロード中",
        "installingUpdate": "アップデート中、まもなく再起動…",
        "updateCheckFailed": "アップデートの確認に失敗しました",
        "updateNotPossible": "自動更新できませんでした。GitHub Releases を開きました",
        "updateDownloadFailed": "ダウンロードに失敗しました。GitHub Releases を開きました",
        "updateMountFailed": "インストールに失敗しました。GitHub Releases を開きました",
        "homebrewUpdate": "Homebrewでインストールされているため、ターミナルで brew upgrade --cask ba-click を実行してください",
        "trailAlwaysVisible": "トレイルを常に表示",
        "trailHelp": "オフにすると、マウスボタンを押しながらドラッグしたときだけ表示されます",
        "rightClickEffect": "右クリックエフェクト",
        "middleClickEffect": "中クリックエフェクト",
        "powerConnectedOnly": "電源接続時のみ有効",
        "powerConnectedOnlyHelp": "バッテリー駆動中はエフェクトを一時停止し、消費を最小限に抑えます",
        "resetToDefaults": "デフォルトに戻す",
        "resetConfirm": "すべてのエフェクト設定をデフォルトに戻しますか?",
        "cancel": "キャンセル",
        "colorWheel": "色相環",
        "themeColor": "テーマカラー",
        "classicBlue": "標準の青に戻す",
        "automaticPointerColors": "他のポインタに自動で色を割り当てる",
        "automaticPointerColorsHelp": "他のポインタに出現順に色を割り当てます。右側の丸は最初の4色です。",
        "tintedRings": "リングの色を強調",
        "pointerSettings": "ポインタ設定",
        "pointerColors": "ポインタの色",
        "pointerRules": "アプリのルール",
        "pointerRuleHelp": "マウスイベントを送信したアプリと保存済みのルールを表示します。固定色は自動配色がオフでも有効です。",
        "noPointerApps": "他のポインタがまだ検出されていません。\n他のアプリからマウスを動かすかクリックしてください。",
        "pointerColorHelp": "ポインタの出現順に割り当てます。色をクリックして編集し、リセットでテーマに戻せます。",
        "addPointerColor": "次の色を追加",
        "pointerNumber": "他のポインタ %d",
        "customColor": "カスタム",
        "followTheme": "テーマに連動",
        "savedRule": "保存済み",
        "seenThisRun": "検出済み",
        "ruleAuto": "自動",
        "rulePrimary": "メイン",
        "ruleFixed": "固定色",
        "trailThickness": "トレイルの太さ",
        "trailGlow": "トレイルの光の強さ",
        "clickSize": "クリック時のサイズ",
        "clickBrightness": "クリック時の明るさ",
        "clickDiskOpacity": "中心円の不透明度",
        "triangleOpacity": "三角粒子の不透明度",
        "refreshRate": "リフレッシュレート",
        "checkForUpdates": "アップデートを確認",
        "checkingUpdates": "アップデートを確認中…",
        "openGitHub": "GitHub リポジトリ",
        "openPanel": "管理パネルを開く",
        "quit": "BA Click を終了",
        "clickCountEnabled": "クリック統計",
        "clickCountLabel": "%d 回クリック",
        "language": "言語",
        "forceTopmost": "強制最前面表示",
        "forceTopmostHelp": "システムの非公開APIで、Dockやメニュー、ロック画面より前面にエフェクトを表示します。オフにするとウィンドウを一瞬再構築します",
    ]

    /// Localized string for `key` in the resolved language.
    static func t(_ key: String) -> String {
        guard let pair = strings[key] else { return key }
        switch resolved() {
        case .zh: return pair.zh
        case .ja: return ja[key] ?? pair.en
        case .system, .en: return pair.en
        }
    }

    /// "v0.2.2 已是最新版本" — the "upToDate" entry is a "%@" template; the
    /// RUNNING version is substituted here (a beta/dev build is "up to date"
    /// while newer than the release feed, and the label must reflect what is
    /// actually running, not the release feed).
    static func upToDateLabel(currentVersion: String) -> String {
        t("upToDate").replacingOccurrences(
            of: "%@",
            with: "v\(currentVersion)"
        )
    }
}
