import Foundation
// Run with: swiftc App/WhenParser.swift Tests/main.swift -o /tmp/t && /tmp/t
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Brussels")!
let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
let now = f.date(from: "2026-12-27 16:00")!   // a Sunday
var bad = 0
func t(_ s: String, _ title: String, _ date: String?, alarm: Bool = false, days: [Int] = []) {
    let r = WhenParser.parse(s, now: now, calendar: cal), d = r.date.map(f.string(from:))
    if r.title != title || d != date || r.alarm != alarm || r.weekdays != days { bad += 1; print("FAIL \(s)\n  got  \(r.title) | \(d ?? "-") | \(r.alarm) | \(r.weekdays)\n  want \(title) | \(date ?? "-") | \(alarm) | \(days)") }
}
func l(_ got: [String], _ want: [String]) { if got != want { bad += 1; print("FAIL got \(got) want \(want)") } }
t("Remember to call my friend before 5pm", "Call my friend", "2026-12-27 16:30")
t("n'oublie pas d'appeler mon ami demain à 17h", "Appeler mon ami", "2026-12-28 17:00")
t("rappelle-moi de payer la facture vendredi", "Payer la facture", "2027-01-01 09:00")
t("Mets une alarme demain à 5h50 pour courir", "Courir", "2026-12-28 05:50", alarm: true)
t("mets une alarme à 5h50", "", "2026-12-28 05:50", alarm: true)
t("Set an alarm for 6:15 am tomorrow", "", "2026-12-28 06:15", alarm: true)
t("test dans 5 minutes", "Test", "2026-12-27 16:05")
t("sortir le linge dans 1h30", "Sortir le linge", "2026-12-27 17:30")
t("call the garage in an hour", "Call the garage", "2026-12-27 17:00")
t("email the bank tomorrow morning", "Email the bank", "2026-12-28 09:00")
t("dîner avec Sam ce soir à 8h", "Dîner avec Sam", "2026-12-27 20:00")
t("Rendez-vous dentiste le 5 janvier à 14h30", "Rendez-vous dentiste", "2027-01-05 14:30")
t("dentist on January 5 at 2:30 pm", "Dentist", "2027-01-05 14:30")
t("call the bank at 5", "Call the bank", "2026-12-27 17:00")
t("appeler le garage lundi à midi", "Appeler le garage", "2026-12-28 12:00")
t("Me réveiller tous les mardis et vendredis à 5h50", "Me réveiller", "2026-12-29 05:50", alarm: true, days: [3, 6])
t("prendre mes clés", "Prendre mes clés", nil)
t("lire 3 pages", "Lire 3 pages", nil)
l(WhenParser.clauses("Appeler mon ami demain à 17h, acheter du lait et du riz et envoyer un mail au garage"), ["Appeler mon ami demain à 17h", "acheter du lait et du riz", "envoyer un mail au garage"])
l(WhenParser.clauses("call my friend at 5 and buy milk and rice"), ["call my friend at 5", "buy milk and rice"])
l(WhenParser.shopping("Acheter du lait et du riz") ?? [], ["Lait", "Riz"])
l(WhenParser.groceries("il faut du lait, des œufs et du pain"), ["Lait", "Œufs", "Pain"])
l(WhenParser.groceries("don't forget to buy milk and yogurt for Sam"), ["Milk", "Yogurt for Sam"])
print(bad == 0 ? "parser: all passed" : "parser: \(bad) failed"); exit(bad == 0 ? 0 : 1)
