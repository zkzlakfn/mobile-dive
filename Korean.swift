import Foundation

/// Short Korean commands that need no model, and Korean and English names of
/// the same app. The model often asks for "Calculator" on a phone that has 계산기.
enum KoreanWords {
    static func plain(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "&" }
            .split(separator: " ").joined(separator: " ")
    }
    static func korean(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
    }

    private static let please = " ?(?:줘|줘요|주세요|줄래|줄래요|봐|봐요|라|요)?(?: 빨리)?$"
    private static let lead = "^(?:(?:어|음|저기|자|그럼|이제|빨리) )*"
    static let launchShape = lead + "(.+?) ?(?:앱|어플|어플리케이션)?(?:을|를)? ?(?:좀 ?)?(?:빨리 ?)?(?:열어|켜|실행 ?해|실행 ?시켜|띄워)" + please
    static let openingShape = lead + "(.+?) ?(?:앱|어플|어플리케이션)?(?:을|를)? ?(?:열어서|열고|켜서|켜고|실행해서|실행하고|들어가서|에 들어가서|에서) .+$"

    private static func name(_ found: String?, most: Int) -> String? {
        guard let found, korean(found) || found.contains(where: \.isLetter), LaunchName.valid(found) else { return nil }
        let words = found.split(separator: " ")
        // "설정에서 블루투스" is more than a name.
        guard words.count <= most, !words.contains(where: { word in ["에서", "하고", "열고", "켜고", "그리고", "해서"].contains(where: { word.hasSuffix($0) }) }) else { return nil }
        return found
    }
    /// The whole sentence only opens an app: "계산기 열어줘".
    static func launch(_ words: String) -> String? {
        guard korean(words) else { return nil }
        let found = name(OwnerWords.match(launchShape, plain(words)), most: 3)
        // "알람 켜줘" wants the alarm, not the Clock app.
        return ["알람", "타이머", "스톱워치", "녹음기"].contains(found ?? "") ? nil : found
    }
    /// The app a longer request begins with: "쿠팡에서 휴지 찾아줘".
    static func opening(_ words: String) -> String? {
        guard korean(words) else { return nil }
        return name(OwnerWords.match(openingShape, plain(words)), most: 2)
    }
    static func instant(_ words: String) -> [Gesture]? {
        guard korean(words) else { return nil }
        let text = plain(words)
        func says(_ shape: String) -> Bool { OwnerWords.match("^(" + shape + ")$", text) != nil }
        if says("홈 ?(?:화면)?(?:으로)? ?(?:가|가줘|가 줘|나가|나가줘|이동해줘|이동)") { return [.home] }
        if says("(?:뒤로|이전으로|이전 화면으로) ?(?:가|가줘|가 줘|돌아가|돌아가줘)?") { return [.drag(0.004, 0.5, 0.72, 0.5, 0.2)] }
        if says("(?:아래로|밑으로|스크롤) ?(?:스크롤 ?)?(?:내려|내려줘|내려 줘|해줘|해 줘)|아래로 스크롤") { return [.drag(0.5, 0.72, 0.5, 0.28, 0.16)] }
        if says("(?:위로|스크롤) ?(?:스크롤 ?)?(?:올려|올려줘|올려 줘)|위로 스크롤(?: ?해 ?줘)?") { return [.drag(0.5, 0.28, 0.5, 0.72, 0.16)] }
        return launch(words).map { [.open($0)] }
    }

    static func stops(_ words: String) -> Bool {
        ["그만", "그만해", "그만해줘", "멈춰", "멈춰줘", "멈춰 줘", "정지", "중지", "취소", "취소해", "취소해줘", "스톱", "스탑", "하지마", "하지 마", "아니 그만", "아니야 그만"].contains(plain(words))
    }
    static func hangsUp(_ words: String) -> Bool {
        ["끊어", "끊어줘", "전화 끊어", "전화 끊어줘", "통화 끊어", "통화 끊어줘", "통화 종료", "통화 종료해", "통화 종료해줘", "통화 끝내", "통화 끝내줘"].contains(plain(words))
    }
    /// A Korean button or sentence that spends money, and not a list of past orders.
    static func costs(_ text: String) -> Bool {
        guard !text.contains("내역"), !text.contains("목록") else { return false }
        return ["결제", "구매", "주문", "송금", "이체", "구독", "후원", "충전하기"].contains(where: { text.contains($0) })
    }

    /// Apps of iOS itself, whatever language their label is in.
    private static let systemApps: [String: [String]] = [
        "com.apple.calculator": ["계산기", "calculator"],
        "com.apple.Preferences": ["설정", "settings"],
        "com.apple.mobilecal": ["캘린더", "달력", "calendar"],
        "com.apple.mobileslideshow": ["사진", "사진첩", "앨범", "갤러리", "photos"],
        "com.apple.camera": ["카메라", "camera"],
        "com.apple.mobilenotes": ["메모", "메모장", "notes"],
        "com.apple.reminders": ["미리 알림", "리마인더", "reminders"],
        "com.apple.mobiletimer": ["시계", "알람", "타이머", "스톱워치", "clock"],
        "com.apple.weather": ["날씨", "weather"],
        "com.apple.Maps": ["지도", "애플 지도", "maps", "apple maps"],
        "com.apple.mobilesafari": ["사파리", "safari"],
        "com.apple.mobilemail": ["메일", "mail"],
        "com.apple.MobileSMS": ["메시지", "문자", "messages"],
        "com.apple.mobilephone": ["전화", "phone"],
        "com.apple.MobileAddressBook": ["연락처", "주소록", "contacts"],
        "com.apple.AppStore": ["앱스토어", "앱 스토어", "app store"],
        "com.apple.Music": ["음악", "애플 뮤직", "music", "apple music"],
        "com.apple.DocumentsApp": ["파일", "files"],
        "com.apple.Health": ["건강", "health"],
        "com.apple.Passbook": ["지갑", "애플 지갑", "wallet"],
        "com.apple.shortcuts": ["단축어", "shortcuts"],
        "com.apple.findmy": ["나의 찾기", "find my"],
        "com.apple.VoiceMemos": ["음성 메모", "녹음기", "voice memos"],
        "com.apple.Home": ["홈 앱", "home"],
        "com.apple.podcasts": ["팟캐스트", "podcasts"],
        "com.apple.iBooks": ["도서", "books"],
        "com.apple.Translate": ["번역", "translate"],
        "com.apple.facetime": ["페이스타임", "facetime"],
    ]
    /// Other apps are only looked up among those on this phone.
    private static let others: [[String]] = [
        ["카카오톡", "카톡", "kakaotalk", "kakao talk"], ["쿠팡", "coupang"], ["쿠팡이츠", "coupang eats"],
        ["네이버", "naver"], ["네이버 지도", "네이버지도", "naver map", "naver maps"], ["카카오맵", "kakaomap", "kakao map"],
        ["유튜브", "youtube"], ["유튜브 뮤직", "youtube music"], ["인스타그램", "인스타", "instagram"], ["페이스북", "facebook"],
        ["토스", "toss"], ["배달의민족", "배민", "baemin"], ["요기요", "yogiyo"], ["당근", "당근마켓", "karrot", "daangn"],
        ["카카오 t", "카카오t", "카카오택시", "kakao t"], ["카카오뱅크", "kakaobank", "kakao bank"], ["카카오페이", "kakaopay", "kakao pay"],
        ["넷플릭스", "netflix"], ["크롬", "구글 크롬", "chrome", "google chrome"], ["구글", "google"], ["지메일", "gmail"], ["구글 지도", "구글맵", "google maps"],
        ["클로드", "claude"], ["챗지피티", "챗gpt", "chatgpt"], ["텔레그램", "telegram"], ["디스코드", "discord"], ["스마트싱스", "smartthings"],
        ["사이드스토어", "sidestore"], ["티빙", "tving"], ["11번가", "11st"], ["지마켓", "gmarket"], ["알리익스프레스", "알리", "aliexpress"], ["틱톡", "tiktok"], ["스레드", "threads"],
    ]
    private static func same(_ one: String, _ two: String) -> Bool {
        one.filter { $0 != " " } == two.filter { $0 != " " }
    }
    static func systemApp(_ name: String) -> String? {
        let name = plain(name)
        return systemApps.first { $0.value.contains { same($0, name) } }?.key
    }
    /// The name itself first, then what else the same app is called.
    static func names(_ name: String) -> [String] {
        let bare = plain(name)
        return [name] + (others.first { $0.contains { same($0, bare) } } ?? []).filter { $0 != name.lowercased() }
    }
}
