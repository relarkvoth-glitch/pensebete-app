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
func x(_ s: String, _ title: String, _ dates: [String]) {
    let r = WhenParser.expand(s).map { WhenParser.parse($0, now: now, calendar: cal) }, d = r.map { $0.date.map(f.string(from:)) ?? "-" }
    if d != dates || r.contains(where: { $0.title != title }) { bad += 1; print("FAIL \(s)\n  got  \(r.map(\.title)) | \(d)\n  want \(title) | \(dates)") }
}
x("arroser les plantes tous les jours à 9h et à 20h", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes 2 fois par jour à 9h et 20h", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes deux fois par jour", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("water the plants every day at 9am and 8pm", "Water the plants", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("water the plants every day at 8:30, 14:00 and 20:15", "Water the plants", ["2026-12-28 08:30", "2026-12-28 14:00", "2026-12-27 20:15"])
x("arroser les plantes tous les jours à midi", "Arroser les plantes", ["2026-12-28 12:00"])
x("appeler le garage demain à 10h", "Appeler le garage", ["2026-12-28 10:00"])
x("je dois arroser les plantes 2 fois par jour", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes 2x par jour", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes 2x/jour à 9h et 20h", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes une fois à 9h et une fois à 20h parce que je dois le faire 2 fois par jour", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes matin et soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes deux fois par jour, matin et soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les jours matin et soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les matins et tous les soirs", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les jours à 9h du matin et 8h du soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les jours à 9h le matin et à 20h le soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes matin et soir à 9h et à 20h", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes une fois le matin et une fois le soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("2 fois par jour arroser les plantes", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("tous les jours à 9h et 20h arroser les plantes", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les jours à 9h00 et à 20h00", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("rappelle-moi d'arroser les plantes deux fois par jour à 9h et à 20h", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("water the plants every morning and evening", "Water the plants", ["2026-12-28 09:00", "2026-12-27 20:00"])
x("arroser les plantes tous les matins", "Arroser les plantes", ["2026-12-28 09:00"])
x("arroser les plantes tous les soirs à 21h", "Arroser les plantes", ["2026-12-27 21:00"])
x("arroser les plantes matin, midi et soir", "Arroser les plantes", ["2026-12-28 09:00", "2026-12-28 12:00", "2026-12-27 20:00"])
x("appeler le garage demain à 9h du matin", "Appeler le garage", ["2026-12-28 09:00"])
x("dîner ce soir à 8h", "Dîner", ["2026-12-27 20:00"])
for s in ["arroser les plantes matin et soir", "arroser les plantes 2 fois par jour"] { if !WhenParser.expand(s).allSatisfy({ WhenParser.parse($0, now: now, calendar: cal).weekdays.count == 7 }) { bad += 1; print("FAIL not daily: \(s)") } }
if !WhenParser.routine("arroser les plantes 2 fois par jour") || WhenParser.routine("lait et pain") { bad += 1; print("FAIL routine") }
func m(_ s: String, _ title: String, _ from: Int, _ to: Int, _ date: String) {
    let r = WhenParser.parse(s, now: now, calendar: cal), d = r.date.map(f.string(from:)) ?? "-"
    if r.title != title || r.monthly?.from != from || r.monthly?.to != to || d != date { bad += 1; print("FAIL \(s)\n  got  \(r.title) | \(r.monthly.map { "\($0.from)-\($0.to)" } ?? "-") | \(d)\n  want \(title) | \(from)-\(to) | \(date)") }
}
m("je dois envoyer le relevé chaque mois à la banque genre entre le 30 et le 2 du mois qui arrive", "Envoyer le relevé à la banque", 30, 2, "2026-12-30 09:00")
m("Envoyer par mail le relevé à la banque entre le 30 et le 2 de chaque mois", "Envoyer par mail le relevé à la banque", 30, 2, "2026-12-30 09:00")
m("payer l'eau tous les mois du 25 au 28 à 18h", "Payer l'eau", 25, 28, "2026-12-27 18:00")
m("arroser le cactus le 5 de chaque mois", "Arroser le cactus", 5, 5, "2027-01-05 09:00")
m("payer l'eau tous les 1er du mois", "Payer l'eau", 1, 1, "2027-01-01 09:00")
m("faire les comptes à la fin de chaque mois", "Faire les comptes", 31, 31, "2026-12-31 09:00")
m("send the statement between the 30th and the 2nd of every month", "Send the statement", 30, 2, "2026-12-30 09:00")
do {
    let p = Monthly(from: 30, to: 2), at: (String) -> Date = { f.date(from: $0)! }, s: (Date) -> String = f.string(from:)
    l([s(p.next(after: at("2026-12-30 09:00"), cal)), s(p.next(after: at("2027-01-02 21:00"), cal)), s(p.next(after: at("2027-01-30 09:00"), cal)), s(p.next(after: at("2027-03-01 12:00"), cal))], ["2027-01-30 09:00", "2027-01-30 09:00", "2027-02-28 09:00", "2027-03-30 09:00"])
    l(p.days(from: at("2026-12-30 09:00"), cal).map(s), ["2026-12-30 09:00", "2026-12-31 09:00", "2027-01-01 09:00", "2027-01-02 09:00"])
    l([s(p.first(at("2026-12-30 15:40"), cal)), s(p.first(at("2027-01-02 08:00"), cal)), s(p.first(at("2027-01-03 08:00"), cal))], ["2026-12-30 16:10", "2027-01-02 09:00", "2027-01-30 09:00"])
}
func h(_ s: String, _ title: String, _ calm: Bool, _ date: String? = nil) {
    let r = WhenParser.parse(s, now: now, calendar: cal), d = r.date.map(f.string(from:))
    if r.title != title || r.someday != calm || d != date { bad += 1; print("FAIL \(s)\n  got  \(r.title) | \(r.someday) | \(d ?? "-")\n  want \(title) | \(calm) | \(date ?? "-")") }
}
h("acheter du café la prochaine fois que je vais au magasin", "Acheter du café", true)
h("quand je vais au magasin acheter des piles", "Acheter des piles", true)
h("je dois acheter des piles quand j'irai faire les courses", "Acheter des piles", true)
h("acheter des piles pour le jour où j'y vais", "Acheter des piles", true)
h("acheter du café la prochaine fois que je vais faire les courses", "Acheter du café", true)
h("trier les photos, pas pressé", "Trier les photos", true)
h("un jour repeindre le garage", "Repeindre le garage", true)
h("buy batteries next time I go to the shop", "Buy batteries", true)
h("fix the shelf, no rush", "Fix the shelf", true)
h("demander l'heure quand je serai rentré", "Demander l'heure quand je serai rentré", true)
h("prendre un jour de congé", "Prendre un jour de congé", false)
h("appeler le garage dans un jour", "Appeler le garage", false, "2026-12-28 09:00")
h("acheter du café demain", "Acheter du café", false, "2026-12-28 09:00")
l(WhenParser.clauses("Appeler mon ami demain à 17h, acheter du lait et du riz et envoyer un mail au garage"), ["Appeler mon ami demain à 17h", "acheter du lait et du riz", "envoyer un mail au garage"])
l(WhenParser.clauses("call my friend at 5 and buy milk and rice"), ["call my friend at 5", "buy milk and rice"])
l(WhenParser.shopping("Acheter du lait et du riz") ?? [], ["Lait", "Riz"])
l(WhenParser.groceries("il faut du lait, des œufs et du pain"), ["Lait", "Œufs", "Pain"])
l(WhenParser.groceries("don't forget to buy milk and yogurt for Sam"), ["Milk", "Yogurt for Sam"])
l(WhenParser.missing("je n'ai pas trouvé le lait et les piles", strict: true) ?? [], ["Lait", "Piles"])
l(WhenParser.missing("Pas trouvé de café", strict: true) ?? [], ["Café"])
l(WhenParser.missing("il n'y avait plus de pain", strict: true) ?? [], ["Pain"])
l(WhenParser.missing("I couldn't find the batteries", strict: true) ?? [], ["Batteries"])
l(WhenParser.missing("pas trouvé piles", strict: false) ?? [], ["Piles"])
l(WhenParser.missing("je n'ai pas trouvé mes clés", strict: true) ?? [], [])
l(WhenParser.missing("acheter du lait", strict: false) ?? [], [])
l([WhenParser.key("Piles"), WhenParser.key("Café")], ["pile", "cafe"])
print(bad == 0 ? "parser: all passed" : "parser: \(bad) failed"); exit(bad == 0 ? 0 : 1)
