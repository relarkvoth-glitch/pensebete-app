"""Writes the AltStore-style source that SideStore and similar apps read."""
import datetime, json, os
repo, run = os.environ["REPO"], os.environ["RUN"]
v, raw = f"1.0.{run}", f"https://raw.githubusercontent.com/{repo}/source"
size, date = os.path.getsize("PenseBete.ipa"), datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
url, note = f"https://github.com/{repo}/releases/download/v{v}/PenseBete.ipa", os.environ.get("NOTE", "")
about = "À faire, courses, dictée, rappels qui reviennent jusqu'à ce que ce soit coché, et vraies alarmes. La liste reste sur l'iPhone."
app = {"name": "Pense-bête", "bundleIdentifier": "com.relarkvoth.pensebete", "developerName": "relarkvoth-glitch", "subtitle": "Pour ne plus rien oublier",
       "localizedDescription": about, "iconURL": f"{raw}/icon.png", "tintColor": "2440E8", "category": "utilities",
       "versions": [{"version": v, "buildVersion": run, "date": date, "localizedDescription": note, "downloadURL": url, "size": size, "minOSVersion": "26.0"}],
       "appPermissions": {"entitlements": [], "privacy": {
           "NSAlarmKitUsageDescription": "Pour faire sonner les alarmes que tu demandes. / To ring the alarms you ask for.",
           "NSMicrophoneUsageDescription": "Pour dicter tes rappels. / To dictate your reminders.",
           "NSSpeechRecognitionUsageDescription": "Pour transformer ta voix en texte. / To turn your voice into text."}},
       # Older readers look for the version here.
       "version": v, "versionDate": date, "versionDescription": note, "downloadURL": url, "size": size}
json.dump({"name": "Pense-bête", "identifier": "com.relarkvoth.source", "subtitle": about, "iconURL": f"{raw}/icon.png", "sourceURL": f"{raw}/source.json",
           "website": f"https://github.com/{repo}", "tintColor": "2440E8", "apps": [app], "news": []}, open("src/source.json", "w"), ensure_ascii=False, indent=2)
