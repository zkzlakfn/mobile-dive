# 무료 Apple 계정(SideStore)과 한국어용으로 원본 코드를 고칩니다. codemagic.yaml이 실행합니다.
import re
import shutil
from pathlib import Path

ID = 'io.github.zkzlakfn.mobiledive'
HERE = Path(__file__).resolve().parent

def swap(path, pairs):
    file = Path(path)
    text = file.read_text()
    for old, new in pairs:
        if text.count(old) != 1:
            raise SystemExit(f'{path}: 고칠 곳을 찾지 못했습니다: {old[:60]!r}')
        text = text.replace(old, new)
    file.write_text(text)

# 1. VPN 확장과 유료 계정 권한 빼기. 다이나믹 아일랜드 확장은 남깁니다
swap('iOS/project.yml', [
    ('PRODUCT_BUNDLE_IDENTIFIER: io.github.pallavag.skydive.live\n', f'PRODUCT_BUNDLE_IDENTIFIER: {ID}\n'),
    ('      - target: MobileDiveRoute\n        embed: true\n', '      - target: DiveKeyboard\n        embed: true\n'),
    ('PRODUCT_BUNDLE_IDENTIFIER: io.github.pallavag.skydive.live.Controls\n', f'PRODUCT_BUNDLE_IDENTIFIER: {ID}.Controls\n'),
    ('        # Its own identifier is the group it shares with the app.\n        DiveControlGroup: $(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)\n', ''),
    ('        com.apple.developer.networking.networkextension: [packet-tunnel-provider]\n', ''),
    ('        keychain-access-groups:\n          - "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)"\n          - "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER).Controls"\n', ''),
    # 한국어 아이폰에서는 한국어로 듣게 합니다. 앱별 언어 설정에서 영어로 바꿀 수 있습니다.
    ('        DiveControlGroup: $(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER).Controls\n',
     '        CFBundleLocalizations: [en, ko]\n'),
])
project = Path('iOS/project.yml')
KEYBOARD = f'''  DiveKeyboard:
    type: app-extension
    platform: iOS
    sources: [Keyboard]
    info:
      path: KeyboardInfo.plist
      properties:
        CFBundleDisplayName: Mobile Dive
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        CFBundleShortVersionString: $(MARKETING_VERSION)
        NSAppTransportSecurity:
          NSAllowsLocalNetworking: true
        NSExtension:
          NSExtensionPointIdentifier: com.apple.keyboard-service
          NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).KeyboardViewController
          NSExtensionAttributes:
            IsASCIICapable: true
            PrefersRightToLeft: false
            PrimaryLanguage: ko-KR
            RequestsOpenAccess: true
    settings:
      base:
        TARGETED_DEVICE_FAMILY: "1"
        PRODUCT_BUNDLE_IDENTIFIER: {ID}.Keyboard
        APPLICATION_EXTENSION_API_ONLY: YES
        SKIP_INSTALL: YES
'''
text, count = re.subn(r'(?ms)^  MobileDiveRoute:\n.*?(?=^  DiveControls:)', KEYBOARD, project.read_text())
if count != 1:
    raise SystemExit('iOS/project.yml: 확장 부분을 찾지 못했습니다')
project.write_text(text)

# 2. 자체 VPN 대신 이미 켜져 있는 LocalDevVPN만 쓰기
swap('iOS/App/RecoveryTunnel.swift', [
    ('        try await NETunnelProviderManager.loadAllFromPreferences().first {\n'
     '            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == providerID\n'
     '        }\n', '        nil\n'),
    ('                    shared=true;displaced=false\n                    return\n                }\n            }\n',
     '                    shared=true;displaced=false\n                    return\n                }\n            }\n'
     '            if !shared {throw FlightFault.vpnStart}\n'),
])
swap('iOS/App/FlightFault.swift', [
    ('    static let vpnStart = Self(code: 21, title: "The local VPN didn’t start",\n'
     '        message: "Another VPN or a VPN rule may be holding the connection.",\n'
     '        steps: ["Open **Settings › General › VPN & Device Management** and disconnect other VPNs.",\n'
     '                "Turn off **Connect On Demand** for any VPN that keeps coming back.",\n',
     '    static let vpnStart = Self(code: 21, title: "LocalDevVPN을 켜 주세요",\n'
     '        message: "이 버전은 LocalDevVPN으로 아이폰에 연결합니다.",\n'
     '        steps: ["**LocalDevVPN** 앱을 열고 **Connect**를 누르세요.",\n'
     '                "Mobile Dive로 돌아오세요.",\n'),
])

# 3. 제어 센터 버튼은 앱과 상태를 나눌 권한이 없어 빼고, 다이나믹 아일랜드만 남기기
swap('iOS/Controls/CallButton.swift', [('        CallButton()\n', '')])

# 4. 한국어 명령과 한국어 앱 이름 (iOS/App/Korean.swift)
shutil.copy(HERE / 'Korean.swift', 'iOS/App/Korean.swift')
swap('iOS/App/FlightDriver.swift', [
    ('    func resolve(_ name:String)async->String? {\n',
     '    func resolve(_ name:String)async->String? {\n'
     '        if let own=KoreanWords.systemApp(name) {return own}\n'
     '        for other in KoreanWords.names(name) {\n'
     '            if let found=await lookup(other) {return found}\n'
     '        }\n'
     '        return nil\n'
     '    }\n'
     '    private func lookup(_ name:String)async->String? {\n'),
    # 5. 한글 입력: Mobile Dive 키보드가 있으면 글자를 키보드로 보내기
    ('    func issue(_ input:Gesture,app:String?=nil,before:TimeInterval)async ->Delivery {\n',
     '    func issue(_ input:Gesture,app:String?=nil,before:TimeInterval)async ->Delivery {\n'
     '        guard case let .text(words)=input,KeyboardBridge.installed,!stopped else {return await press(input,app:app,before:before)}\n'
     '        switch await KeyboardBridge.shared.enter(words,next:{ [self] steps in await nextKeyboard(steps) }) {\n'
     '        case .typed:return .sent\n'
     '        case .uncertain:return .uncertain\n'
     '        case .absent:return await press(input,app:app,before:ProcessInfo.processInfo.systemUptime+1)\n'
     '        }\n'
     '    }\n'
     '    /// Control-Space, as on a keyboard that is plugged in.\n'
     '    private func nextKeyboard(_ steps:Int)async {\n'
     '        await serial { [self] in\n'
     '            guard !stopped,let d=link.device else {return}\n'
     '            if let said=rr_device_button(d,"nextkeyboard\\(steps)") {rr_string_free(said)}\n'
     '        }\n'
     '    }\n'
     '    private func press(_ input:Gesture,app:String?,before:TimeInterval)async ->Delivery {\n'),
])
swap('iOS/App/PhoneMove.swift', [
    ('        if let page = WebPlace.asked(words) { return [.page(page)] }\n',
     '        if let steps = KoreanWords.instant(words) { return steps }\n'
     '        if let page = WebPlace.asked(words) { return [.page(page)] }\n'),
    ('    static func opening(_ words: String) -> String? {\n',
     '    static func opening(_ words: String) -> String? {\n'
     '        if let app = KoreanWords.opening(words) { return app }\n'),
])
swap('iOS/App/MindStep.swift', [
    ('        let plain = words.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")\n',
     '        if KoreanWords.hangsUp(words) { return .hangUp }\n'
     '        if KoreanWords.stops(words) { return .stop }\n'
     '        let plain = words.lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")\n'),
    # 한국어 결제 버튼도 누르기 전에 물어보기
    ('    static func costs(_ name: String) -> Bool { name.range(',
     '    static func costs(_ name: String) -> Bool { KoreanWords.costs(name) || name.range('),
    ('"keyboard_enter"].contains(kind) else { return nil }\n        func has(',
     '"keyboard_enter"].contains(kind) else { return nil }\n'
     '        if KoreanWords.costs(say) { return say }\n        func has('),
    # 앱을 못 열었는데 열었다고 말하지 않게 하기
    ('    private var past = [MindStep]()\n',
     '    private var past = [MindStep]()\n'
     '    /// An app that was asked for did not open, and nothing was tapped since.\n'
     '    private(set) var unopened = false\n'),
    ('        circles = 0\n        rescued = false\n    }\n',
     '        circles = 0\n        rescued = false\n        unopened = false\n    }\n'),
    ('        last = step\n        past.append(step)\n',
     '        if step.kind == "open_app" { if trouble != nil { unopened = true } else if step.move.name == "open_app" { unopened = false } }\n'
     '        else if step.kind == "click", trouble == nil { unopened = false }\n'
     '        last = step\n        past.append(step)\n'),
])
swap('iOS/App/RouterCall.swift', [
    ('                    var move = step.move\n',
     '                    var move = step.move\n'
     '                    if let words = step.types, KoreanWords.korean(words), !KeyboardBridge.installed { move = ("reply", ["text": "한글을 입력하려면 설정 > 일반 > 키보드에서 Mobile Dive 키보드를 추가하고 전체 접근 허용을 켜 주세요."]) }\n'
     '                    if step.kind == "status", trail.unopened { move = ("reply", ["text": "앱을 열지 못했어요."]) }\n'),
    ('let failed = ["I couldn’t", ', 'let failed = ["앱을 열지 못했어요", "I couldn’t", '),
])
swap('iOS/App/FlightPolicy.swift', [
    ('        case .text(let text):return layout.strokes(for: text) != nil\n',
     '        case .text(let text):return layout.strokes(for: text) != nil || KeyboardBridge.installed\n'),
])
swap('iOS/App/FlightLive.swift', [
    ('        ticket=id;tunnel=route;driver=control;link=path\n',
     '        ticket=id;tunnel=route;driver=control;link=path\n        if !test {KeyboardBridge.shared.start()}\n'),
    ('        voice.finish()\n        ticket=UUID()\n',
     '        voice.finish()\n        KeyboardBridge.shared.stop()\n        ticket=UUID()\n'),
])
shutil.copy(HERE / 'KeyboardBridge.swift', 'iOS/App/KeyboardBridge.swift')
Path('iOS/Keyboard').mkdir()
shutil.copy(HERE / 'KeyboardViewController.swift', 'iOS/Keyboard/KeyboardViewController.swift')
swap('Tools/prepare.sh', [
    ('rsync -a --delete iOS/Controls/ "$src/Controls/"\n',
     'rsync -a --delete iOS/Controls/ "$src/Controls/"\nrsync -a --delete iOS/Keyboard/ "$src/Keyboard/"\n'),
])
swap('iOS/Vendor/RoamRun/RoamRunDevice/src/lib.rs', [
    ('    AppSwitcher,\n    Spotlight,\n}\n', '    AppSwitcher,\n    Spotlight,\n    NextKeyboard(u64),\n}\n'),
    ('    if name == Some("spotlight") {',
     '    if let Some(steps @ 1..=4) = name.and_then(|n| n.strip_prefix("nextkeyboard")).and_then(|n| n.parse::<u64>().ok()) {\n'
     '        return unsafe { run(device, Ok(Input::NextKeyboard(steps))) };\n'
     '    }\n'
     '    if name == Some("spotlight") {'),
    ('const LEFT_COMMAND: u64 = 0xE3;\n', 'const LEFT_COMMAND: u64 = 0xE3;\nconst LEFT_CONTROL: u64 = 0xE0;\n'),
    ('        Input::Spotlight => 80,\n', '        Input::Spotlight => 80,\n        Input::NextKeyboard(steps) => 200 + steps * 240,\n'),
    ('        Input::Spotlight => press(link, &[\n',
     '        Input::NextKeyboard(count) => {\n'
     '            let mut steps = vec![Step::Key(LEFT_CONTROL, ButtonState::Down), Step::Wait(40)];\n'
     '            for _ in 0..*count {\n'
     '                steps.extend([Step::Key(0x2c, ButtonState::Down), Step::Wait(60), Step::Key(0x2c, ButtonState::Up), Step::Wait(180)]);\n'
     '            }\n'
     '            steps.push(Step::Key(LEFT_CONTROL, ButtonState::Up));\n'
     '            press(link, &steps).await\n'
     '        }\n'
     '        Input::Spotlight => press(link, &[\n'),
])

print('수정 완료')
