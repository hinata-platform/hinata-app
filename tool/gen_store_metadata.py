#!/usr/bin/env python3
"""Generate all App Store / Mac App Store / Google Play metadata files that
Fastlane `deliver` (iOS+macOS) and `supply` (Android) upload.

Single source of truth for the store copy (EN-US + DE-DE), so the localized
listings stay in sync. Re-run after editing the copy below:

    python3 tool/gen_store_metadata.py

Length limits enforced (the script aborts if any field is over budget):
  Apple  name<=30 subtitle<=30 keywords<=100 promo<=170 desc<=4000 notes<=4000
  Play   title<=30 short<=80 full<=4000 changelog<=500

Output layout:
  ios/fastlane/metadata/            (app-level: copyright, categories)
  ios/fastlane/metadata/<loc>/      (per-locale: name, subtitle, description, ...)
  ios/fastlane/metadata/review_information/
  macos/fastlane/metadata/...       (mirror; description tuned for desktop)
  android/fastlane/metadata/android/<loc>/  (title, descriptions, changelogs/<code>.txt)
"""
from __future__ import annotations

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

VERSION = "10.4.1"
ANDROID_VERSION_CODE = 89          # pubspec 10.4.1+89
COPYRIGHT = "© 2026 - Rebar Ahmad"
MARKETING_URL = "https://hinata.ahmadre.com"
SUPPORT_URL = "https://hinata.ahmadre.com/en/terms-of-service.html#17-contact"
PRIVACY_URL = "https://hinata.ahmadre.com/en/privacy-policy.html"

# Apple locale codes are en-US / de-DE; Play uses the same here.
APPLE_LOCALES = {"en": "en-US", "de": "de-DE"}
PLAY_LOCALES = {"en": "en-US", "de": "de-DE"}

# ---------------------------------------------------------------------------
# COPY  (edit here)
# ---------------------------------------------------------------------------

NAME = {"en": "hinata", "de": "hinata"}
# The Mac App Store record carries the capitalised name.
MAC_NAME = {"en": "Hinata", "de": "Hinata"}

SUBTITLE = {
    "en": "Self-hosted project tracking",
    "de": "Projekte auf deinem Server",
}

KEYWORDS = {
    "en": "project management,issue tracker,kanban,scrum,sprint,gantt,time tracking,timesheet,self-hosted,wiki",
    "de": "Projektmanagement,Vorgänge,Kanban,Scrum,Sprint,Gantt,Zeiterfassung,Stundenzettel,selbst gehostet",
}

PROMO = {
    "en": "Boards, sprints, Gantt, time tracking, absences and a wiki for your team, on a Hinata Server you run yourself. There is no per-user price and no limit on boards.",
    "de": "Boards, Sprints, Gantt, Zeiterfassung, Abwesenheiten und ein Wiki für dein Team, auf einem Hinata-Server, den du selbst betreibst. Es gibt keinen Preis pro Nutzer.",
}

# Play short description (<=80)
SHORT = {
    "en": "Plan projects, run sprints and track time on your own Hinata Server.",
    "de": "Projekte planen, Sprints führen und Zeiten erfassen auf deinem Hinata-Server.",
}

# Full description (Apple description.txt / Play full_description.txt).
# {platform_note} is filled per platform (mac gets a desktop line), {alarms}
# by ALARMS: the alarm permission exists on iOS (AlarmKit) and Android, not on the Mac.
DESCRIPTION = {
    "en": """Hinata is an open-source app for planning projects and tracking issues. It connects to a Hinata Server that you or your organization run, so your team's work stays on your own infrastructure. There is no per-user price and no limit on boards.

The same app runs on phones, tablets and computers, fits its layout to the screen and has a light and a dark theme. It speaks English, German, Chinese, Hindi, Spanish, Japanese, French, Russian and Arabic, and lays out right to left in Arabic.

PLANNING AND BOARDS
• Scrum and Kanban boards: drag cards between columns, set WIP limits, group the board by epic, assignee or project
• Board, backlog and timeline views of the same work
• Sprints with capacity, story points, burndown and velocity
• Issues in a hierarchy from epic to story to sub-task, with dependencies and labels. You can watch, clone, archive or move them to another project
• Print an issue, or export it as PDF, Excel, Word or XML
• Gantt chart with dependencies, milestones and the critical path
• Project templates: copy a project and set deadlines relative to the project's date, in calendar or working days

TIME AND ABSENCES
• A timer that works as a stopwatch, a countdown or a Pomodoro
• Log time in a list, a calendar or a weekly timesheet, and hand in your timesheet for approval
• Request time off, have it approved and see who is away in a shared team calendar
• Working hours, public holidays and leave balances in one place
• Time reports with a summary, single entries and workload, plus CSV import and export

WORKING TOGETHER
• Comments with replies, emoji reactions and voice messages
• Attach files, photos and videos and open them in a full-screen viewer
• A knowledge base with spaces, sub-pages and Markdown articles. Type @ to link an issue, an article or a colleague
• Project reports with burndown and breakdowns by state, priority and assignee, exported as PDF, CSV or JSON
• A dashboard you arrange yourself, and a weekly summary of what your team finished
• A command palette that searches projects, issues, people and articles
• Notifications in the app, by e-mail and as push for assignments, @mentions and due dates. You choose the days and hours when e-mail and push may reach you
• Git integration with GitHub, GitLab and Bitbucket

FOR ORGANIZATIONS
• Projects and teams with their own workflows, keys and members
• An organization admin role for working hours, approvals, absences, holidays and billing
• Sign in with a password and optional two-factor authentication (TOTP), or through SSO with OpenID Connect, OAuth 2.0, SAML or LDAP
• Self-registration with e-mail verification, and password reset
• Save several servers and switch between them. Each one keeps its own secure session

ACCESSIBILITY
Text colors meet WCAG contrast, touch targets are large and controls have labels for screen readers. Nothing gets cut off at twice the normal text size.

YOUR DATA STAYS ON YOUR SERVER
Hinata collects nothing for itself. Everything you create is stored on the Hinata Server you connect to. Push notifications go through Firebase Cloud Messaging and use only a device token. The app has no tracking and no analytics.
{platform_note}
You need a Hinata Server to sign in. hinata.ahmadre.com explains how to host one yourself.

PERMISSIONS AND WHY HINATA ASKS FOR THEM
• Notifications: assignments, @mentions, replies to your comments and due dates
• Microphone: voice comments, and sound in videos you attach
• Camera and photos: take or pick photos and videos to attach to issues{alarms}
Hinata asks for each permission the first time you use the feature that needs it.""",
    "de": """Hinata ist eine quelloffene App, mit der du Projekte planst und Vorgänge verfolgst. Sie verbindet sich mit einem Hinata-Server, den du oder deine Organisation betreibt. So bleibt die Arbeit deines Teams auf eurer eigenen Infrastruktur. Es gibt keinen Preis pro Nutzer und keine Grenze bei den Boards.

Die App läuft auf Smartphone, Tablet und Computer, im hellen oder dunklen Design. Sprachen: Deutsch, Englisch, Chinesisch, Hindi, Spanisch, Japanisch, Französisch, Russisch und Arabisch (von rechts nach links).

PLANUNG UND BOARDS
• Scrum- und Kanban-Boards: Karten zwischen Spalten ziehen, WIP-Limits setzen, nach Epic, zuständiger Person oder Projekt gruppieren
• Board, Backlog und Zeitleiste als Ansichten derselben Arbeit
• Sprints mit Kapazität, Story Points, Burndown und Velocity
• Vorgänge in einer Hierarchie vom Epic über die Story bis zur Unteraufgabe, mit Abhängigkeiten und Labels. Beobachten, klonen, archivieren oder in ein anderes Projekt verschieben
• Einen Vorgang drucken oder als PDF, Excel, Word oder XML exportieren
• Gantt-Diagramm mit Abhängigkeiten, Meilensteinen und kritischem Pfad
• Projektvorlagen: ein Projekt kopieren und Fristen relativ zum Projektdatum setzen, in Kalender- oder Arbeitstagen

ZEIT UND ABWESENHEITEN
• Ein Timer als Stoppuhr, Countdown oder Pomodoro
• Zeiten in Liste, Kalender oder Stundenzettel erfassen und den Stundenzettel zur Freigabe einreichen
• Urlaub beantragen, genehmigen lassen und im Teamkalender sehen, wer abwesend ist
• Arbeitszeiten, Feiertage und Urlaubskonten an einem Ort
• Zeitberichte mit Übersicht, Einträgen und Auslastung, Import und Export als CSV

ZUSAMMENARBEIT
• Kommentare mit Antworten, Emoji-Reaktionen und Sprachnachrichten
• Dateien, Fotos und Videos anhängen und im Vollbild ansehen
• Eine Wissensdatenbank mit Bereichen, Unterseiten und Markdown-Artikeln. Mit @ verlinkst du einen Vorgang, einen Artikel oder eine Kollegin
• Projektberichte mit Burndown und Auswertungen nach Status, Priorität und zuständiger Person, Export als PDF, CSV oder JSON
• Ein Dashboard, das du selbst zusammenstellst, und eine Wochenübersicht
• Eine Befehlspalette, die Projekte, Vorgänge, Personen und Artikel durchsucht
• Benachrichtigungen in der App, per E-Mail und als Push für Zuweisungen, @Erwähnungen und Fälligkeiten. Du bestimmst, an welchen Tagen und zu welchen Zeiten E-Mails und Push kommen
• Git-Anbindung an GitHub, GitLab und Bitbucket

FÜR ORGANISATIONEN
• Projekte und Teams mit eigenen Workflows, Schlüsseln und Mitgliedern
• Eine Rolle für Organisations-Admins: Arbeitszeiten, Freigaben, Abwesenheiten, Feiertage und Abrechnung
• Anmeldung mit Passwort und optionaler Zwei-Faktor-Authentifizierung (TOTP) oder per SSO mit OpenID Connect, OAuth 2.0, SAML oder LDAP
• Selbst registrieren mit E-Mail-Bestätigung, Passwort zurücksetzen
• Mehrere Server speichern und wechseln, jeder mit eigener sicherer Sitzung

BARRIEREFREIHEIT
Textfarben erfüllen die WCAG-Kontrastwerte, Tippflächen sind groß und Bedienelemente haben Beschriftungen für Screenreader. Auch bei doppelter Schriftgröße wird nichts abgeschnitten.

DEINE DATEN BLEIBEN AUF DEINEM SERVER
Hinata sammelt selbst nichts. Alles, was du anlegst, liegt auf dem Hinata-Server, mit dem du dich verbindest. Push-Benachrichtigungen laufen über Firebase Cloud Messaging und nutzen nur ein Geräte-Token. Die App hat kein Tracking und keine Analyse.
{platform_note}
Zum Anmelden brauchst du einen Hinata-Server. Wie du selbst einen betreibst, steht auf hinata.ahmadre.com.

BERECHTIGUNGEN UND WOFÜR HINATA SIE BRAUCHT
• Benachrichtigungen: Zuweisungen, @Erwähnungen, Antworten auf deine Kommentare und Fälligkeiten
• Mikrofon: Sprachkommentare und Ton in Videos, die du anhängst
• Kamera und Fotos: Fotos und Videos aufnehmen oder auswählen, um sie an Vorgänge anzuhängen{alarms}
Hinata fragt jede Berechtigung erst, wenn du die Funktion zum ersten Mal nutzt.""",
}

PLATFORM_NOTE = {
    ("en", "mac"): "\nOn the Mac, Hinata is a native desktop app that runs in the App Sandbox.\n",
    ("de", "mac"): "\nAuf dem Mac ist Hinata eine native Desktop-App, die in der App-Sandbox läuft.\n",
    ("en", "ios"): "",
    ("de", "ios"): "",
}

# What's new (Apple release_notes.txt / Play changelogs/<code>.txt).
# Apple allows up to 4000; Play changelog up to 500 -> keep this <=500 so both share it.
RELEASE_NOTES = {
    "en": """• Better accessibility: stronger contrast, larger touch targets, screen reader labels
• Text stays readable at twice the size, nothing gets cut off
• Calmer type with one consistent scale across the app
• Settings, organisation and admin pages share one layout and show one section at a time
• Report sick days straight from the absences page
• Smoother glass effects and several smaller fixes""",
    "de": """• Bessere Barrierefreiheit: stärkere Kontraste, größere Tippflächen, Beschriftungen für Screenreader
• Text bleibt auch in doppelter Größe lesbar und wird nicht abgeschnitten
• Ruhigere Schrift mit einer einheitlichen Größenskala
• Einstellungen, Organisation und Adminbereich haben ein gemeinsames Layout mit einem Abschnitt pro Ansicht
• Krankmeldung direkt aus den Abwesenheiten
• Flüssigere Glaseffekte und mehrere kleinere Korrekturen""",
}

# Apple App Review information. The review server, the phone number and the
# sign-in accounts (a member and a moderator) never live here: the repository
# is public. The release lanes read them from the APP_REVIEW_* secrets, put the
# server into these notes and add the moderator on upload.
REVIEW = {
    "first_name": "Rebar",
    "last_name": "Ahmad",
    "email_address": "mail@ahmadre.com",
    "notes": """Hinata is the app for a self-hosted Hinata server. It has no backend of its own, so it first asks which server to connect to. The server in step 2 is a demo server for App Review with sample data only. It is reset every night at 04:00 Berlin time (later while someone is still using it), which also deletes accounts created during the review.

SIGNING IN
1. On first launch the app asks you to agree to its terms of service: zero tolerance for objectionable content and for people who harass others. Tap "Agree and continue".
2. On "Connect to your server", enter {{REVIEW_SERVER}} and tap Connect.
3. Sign in with the account in the Sign-In Information fields. It is a regular member of the demo organization.
4. The server then asks you to agree to its house rules. They end with how reporting and moderation work.

A moderator account is at the end of these notes. Settings is the gear icon on iPhone and the first entry of the profile picture's menu (top right) on iPad and Mac. To switch accounts, open Settings and tap Sign out.

SIGN IN WITH APPLE AND GOOGLE
Both are on for the demo server. Sign out, tap "Sign in with Apple" and use your own Apple ID in Apple's sheet. You get a new account in the demo organization at once, without approval, with the project "Hinata Platform". "Sign in with Google" works the same with your own Google account. Google is never offered without Apple.
To delete the account, open Settings, Danger zone, Delete account and type DELETE. The server also revokes the Sign in with Apple token, so the app leaves the Apple Account's "Sign in with Apple" list. Please delete your own account, not the demo member other reviewers use.

REPORTING
Open the menu of an issue, a comment, a voice message, a file or a knowledge base page and choose "Report …". Every person's profile has the same entry. The issue "Adaptive icon clips on Android 13 themed mode" has a comment, a voice message and a file to try. Pick a reason such as harassment, sexual content or child safety, add a note if needed and send. The reported person never learns who reported. For anything without a menu, use Settings, Help and contact, Report something else.

BLOCKING
Choose "Block person" in the menu of a comment, or Privacy, Block on a person's profile. Nothing the blocked person sets off reaches you any more, and their comments and voice messages are folded away. Settings, Blocked people lists every block.

HOUSE RULES AND CONTACT
Settings, Help and contact holds the house rules, the email address of the server's moderation and the imprint. The sign in screen has a Contact link as well.

MODERATION
Report something first, then sign in with the moderator account and open Settings, Moderation. Reports on the same content form one case, and a new case notifies the moderators at once. A moderator sees the reported content and decides: remove it, suspend the account for a time or for good, or take no action. The author receives a statement of reasons and can appeal. A different moderator decides the appeal.

CONTENT CHECKS AND INTIMATE IMAGES
Texts are checked when they are saved, and clear violations such as threats or hate speech are refused. Uploads are checked by file type. Images are not checked by a machine. Hinata is the closed workspace of one organization, not a public network, and these measures work against non-consensual intimate images:
• Administrators decide who comes in. They can switch self sign-up off and let every new account wait for their approval.
• The house rules forbid sexual and pornographic content.
• "Sexual content" is a report reason, and every new case reaches the moderators at once.
• A removed image goes into a quarantine that only moderators can open. It is deleted after the retention period unless law enforcement was told.

Links open in the system browser. The app has no browser of its own.""",
}

# ---------------------------------------------------------------------------
# WRITER
# ---------------------------------------------------------------------------
WRITTEN: list[str] = []
LIMITS = {"name": 30, "subtitle": 30, "keywords": 100, "promo": 170,
          "title": 30, "short": 80, "desc": 4000, "notes": 4000,
          "changelog": 500}


def _check(kind: str, text: str) -> str:
    lim = LIMITS.get(kind)
    if lim is not None and len(text) > lim:
        sys.exit(f"✗ {kind} too long: {len(text)} > {lim}\n   {text[:80]}...")
    return text


def w(path: str, text: str, kind: str | None = None):
    if kind:
        _check(kind, text)
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    # Leave a file alone when only its trailing newline differs, so a re-run
    # does not churn files that were saved without one.
    if os.path.exists(full):
        with open(full, encoding="utf-8") as f:
            if f.read().rstrip("\n") == text.rstrip("\n"):
                WRITTEN.append(path)
                return
    with open(full, "w", encoding="utf-8") as f:
        f.write(text if text.endswith("\n") else text + "\n")
    WRITTEN.append(path)


ALARMS = {
    "en": "\n• Alarms, if you switch them on: ring the end of a timer or focus interval on the minute",
    "de": "\n• Wecker, wenn du sie einschaltest: das Ende eines Timers oder Fokus-Intervalls pünktlich melden",
}


def apple(base: str, platform: str):
    """base = 'ios' or 'macos'; platform = 'ios' or 'mac' (for platform note)."""
    md = f"{base}/fastlane/metadata"
    w(f"{md}/copyright.txt", COPYRIGHT)
    w(f"{md}/primary_category.txt", "PRODUCTIVITY")
    w(f"{md}/secondary_category.txt", "BUSINESS")
    for lang, loc in APPLE_LOCALES.items():
        names = MAC_NAME if platform == "mac" else NAME
        w(f"{md}/{loc}/name.txt", names[lang], "name")
        w(f"{md}/{loc}/subtitle.txt", SUBTITLE[lang], "subtitle")
        w(f"{md}/{loc}/keywords.txt", KEYWORDS[lang], "keywords")
        w(f"{md}/{loc}/promotional_text.txt", PROMO[lang], "promo")
        note = PLATFORM_NOTE[(lang, platform)]
        w(f"{md}/{loc}/description.txt",
          DESCRIPTION[lang].format(platform_note=note,
                                   alarms=ALARMS[lang] if platform == "ios" else ""), "desc")
        w(f"{md}/{loc}/release_notes.txt", RELEASE_NOTES[lang], "notes")
        w(f"{md}/{loc}/marketing_url.txt", MARKETING_URL)
        w(f"{md}/{loc}/support_url.txt", SUPPORT_URL)
        w(f"{md}/{loc}/privacy_url.txt", PRIVACY_URL)
    # App review information
    ri = f"{md}/review_information"
    for k in ("first_name", "last_name", "email_address", "notes"):
        w(f"{ri}/{k}.txt", REVIEW[k])


def play():
    md = "android/fastlane/metadata/android"
    for lang, loc in PLAY_LOCALES.items():
        w(f"{md}/{loc}/title.txt", NAME[lang], "title")
        w(f"{md}/{loc}/short_description.txt", SHORT[lang], "short")
        w(f"{md}/{loc}/full_description.txt",
          DESCRIPTION[lang].format(platform_note=PLATFORM_NOTE[(lang, "ios")],
                                   alarms=ALARMS[lang]), "desc")
        w(f"{md}/{loc}/changelogs/{ANDROID_VERSION_CODE}.txt",
          RELEASE_NOTES[lang], "changelog")


def main():
    apple("ios", "ios")
    apple("macos", "mac")
    play()
    print(f"✓ wrote {len(WRITTEN)} metadata files (v{VERSION}, "
          f"Android versionCode {ANDROID_VERSION_CODE})")
    for p in WRITTEN:
        print("   ", p)


if __name__ == "__main__":
    main()
