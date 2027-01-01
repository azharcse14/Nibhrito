import Foundation

/// A question split into a period and the words worth looking for.
struct DiaryQuestion {
    var period: DateInterval?
    var keywords: [String] = []

    init(_ text: String, now: Date = .now, calendar: Calendar = .current) {
        let words = BanglaText.words(text)
        var index = 0
        while index < words.count {
            let word = words[index], next = index + 1 < words.count ? words[index + 1] : ""
            if let (period, length) = Self.period(word, next, now, calendar) {
                // The first period wins; later ones are at least not searched for as words.
                self.period = self.period ?? period
                index += length
            } else {
                if !Self.stopWords.contains(word), !keywords.contains(word) { keywords.append(word) }
                index += 1
            }
        }
    }

    private static func period(_ word: String, _ next: String, _ now: Date, _ calendar: Calendar) -> (DateInterval, Int)? {
        func unit(_ component: Calendar.Component, _ offset: Int) -> DateInterval? {
            calendar.date(byAdding: component, value: offset, to: now).flatMap { calendar.dateInterval(of: component, for: $0) }
        }
        func result(_ interval: DateInterval?, _ length: Int) -> (DateInterval, Int)? { interval.map { ($0, length) } }
        let forms = BanglaText.stems(word), nextForms = BanglaText.stems(next)
        func has(_ forms: Set<String>, _ names: String...) -> Bool { names.contains { forms.contains(normal($0)) } }

        let past = has([word], "গত", "আগের", "বিগত"), current = has([word], "এ", "এই", "চলতি")
        if past || current {
            let offset = past ? -1 : 0
            if has(nextForms, "সপ্তাহ") { return result(unit(.weekOfYear, offset), 2) }
            if has(nextForms, "মাস") { return result(unit(.month, offset), 2) }
            if has(nextForms, "বছর") { return result(unit(.year, offset), 2) }
            if past, has(nextForms, "কাল") { return result(unit(.day, -1), 2) }
            if past, has(nextForms, "পরশু") { return result(unit(.day, -2), 2) }
        }
        if has(forms, "আজ", "আজকে") { return result(unit(.day, 0), 1) }
        // A diary looks back, so কাল and পরশু mean the past here.
        if has(forms, "গতকাল", "কাল", "কালকে") { return result(unit(.day, -1), 1) }
        if has(forms, "পরশু", "গতপরশু") { return result(unit(.day, -2), 1) }

        guard let month = months.firstIndex(where: { names in
            // মে must stand alone: "মেয়ের" also shortens to it.
            names.contains("মে") ? word == "মে" : !names.isDisjoint(with: forms)
        }) else { return nil }
        let today = calendar.dateComponents([.year, .month], from: now)
        let named = year(next)
        // Without a year: the latest such month that has begun.
        let year = named ?? (month + 1 <= today.month! ? today.year! : today.year! - 1)
        let date = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1))
        let monthWord = has(nextForms, "মাস")
        return result(date.flatMap { calendar.dateInterval(of: .month, for: $0) }, named != nil || monthWord ? 2 : 1)
    }

    private static func year(_ word: String) -> Int? {
        let digits = word.prefix(4).compactMap(\.wholeNumberValue)
        guard digits.count == 4 else { return nil }
        let value = digits.reduce(0) { $0 * 10 + $1 }
        return (2000...2100).contains(value) ? value : nil
    }

    private static func normal(_ word: String) -> String { BanglaText.words(word).first ?? "" }

    private static let months: [Set<String>] = [
        ["জানুয়ারি", "জানুয়ারী"], ["ফেব্রুয়ারি", "ফেব্রুয়ারী"], ["মার্চ"], ["এপ্রিল"], ["মে"], ["জুন"], ["জুলাই"],
        ["আগস্ট", "অগাস্ট", "আগষ্ট"], ["সেপ্টেম্বর"], ["অক্টোবর"], ["নভেম্বর"], ["ডিসেম্বর"],
    ].map { Set($0.map(normal)) }

    private static let stopWords = Set("""
        আমি আমার আমাকে আমরা আমাদের তুমি তোমার আপনি আপনার সে তার তাকে তারা তাদের ও এ এটা ওটা সেটা এই ওই সেই যে যা যার তা
        কী কি কে কেন কবে কখন কোথায় কেমন কীভাবে কিভাবে কত কয় কোন কোনো কোনটা কার কাকে কাদের
        এবং আর অথবা বা কিন্তু তবে যদি তাহলে জন্য সঙ্গে সাথে থেকে দিয়ে নিয়ে পর্যন্ত মধ্যে সম্পর্কে ব্যাপারে বিষয়ে বিষয় কথা
        না নেই নাই হ্যাঁ খুব অনেক বেশি কিছু সব একটা একটি এক ছিল ছিলাম ছিলো আছে আছি হয় হয়েছে হয়েছিল হয়েছিলো হলো হল হচ্ছে হবে
        করি করে করেছি করেছিলাম করেছে করেছিল করা করছি করতাম বলি বলে বলেছি বলেছিলাম বলেছে বলেছিল বলা বলো বলুন লিখি লিখেছি লিখেছিলাম লেখা লিখেছ
        ভেবেছি ভেবেছিলাম লেগেছে লেগেছিল লাগছে মাস মাসে দিন দিনে বছর বছরে সপ্তাহ সপ্তাহে সময় শেষবার ডায়েরি ডায়েরিতে
        """.split(whereSeparator: \.isWhitespace).map { normal(String($0)) })
}
