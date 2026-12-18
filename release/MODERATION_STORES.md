# Moderation in den Stores (HIN-178)

Was die Pipeline selbst erledigt und was in den Konsolen von Hand bleibt. Die
Stores verlangen für Apps mit Inhalten von Nutzern: Regeln, die man vorher
annimmt, Melden, Blockieren, eine Moderation, die handelt, und einen Kontakt.

## Einmal vorher: ein Prüfserver mit zwei Konten

1. Einen eigenen Prüfserver aufsetzen: eine eigene Instanz mit eigener
   Datenbank, Demo-Daten und ohne echte Mitglieder. Nie den Produktivserver
   nehmen. Wer moderiert, sieht jeden Fall seines Servers, mit Meldungen,
   Inhalten und Dateien, und kann Inhalte entfernen und Konten sperren.
2. Dort zwei **eigene** Konten anlegen, nicht das eigene Konto nehmen: ein
   normales Mitglied und eines mit der Rolle Moderation.
3. Beide in eine Demo-Organisation mit ein paar Vorgängen, Kommentaren, einer
   Datei und einer Wissensseite, damit Melden und Blockieren etwas zum Anklicken
   haben.
4. Auf dem Prüfserver prüfen: Kontakt für Meldungen gesetzt, Hausregeln
   veröffentlicht, Textprüfung „Klare Verstöße ablehnen“ an.
5. „Mit Apple anmelden“ und „Über Google anmelden“ auf dem Prüfserver
   einschalten (Adminbereich, Plattform), Freigabe neuer Konten aus. Prüfer
   legen sich damit mit der eigenen Apple-ID oder dem eigenen Google-Konto ein
   Konto an, landen ohne Freigabe in der Demo-Organisation und löschen es
   danach wieder. Die Hinweise unten setzen das voraus.
6. Den Prüfserver regelmäßig zurücksetzen, damit Konten und Meldungen der
   Prüfer nicht liegen bleiben. Die Hinweise nennen einen nächtlichen Reset.

   Mit dem Profil `demo` (`HINATA_DEMO_*`) erledigt der Server 2, 3, 5 und 6
   selbst: Demo-Daten, die Konten `reviewer` und `moderator`, Anmeldung mit
   Apple und Google an, Beitritt neuer Konten ins Projekt HIN und ein Reset jede
   Nacht um 04:00 Uhr Berliner Zeit.
7. Repository-Secrets in `hinata-platform/hinata-app` setzen:
   - `APP_REVIEW_SERVER`: die Adresse des Prüfservers, etwa
     `https://review.example.org`
   - `APP_REVIEW_PHONE`: eine Nummer, unter der App Review jemanden erreicht
   - `APP_REVIEW_DEMO_USER`, `APP_REVIEW_DEMO_PASSWORD` (Mitglied)
   - `APP_REVIEW_MODERATOR_USER`, `APP_REVIEW_MODERATOR_PASSWORD` (Moderation)

Ohne die sechs Secrets bricht „Publish (button)“ für iOS und macOS vor dem
Build ab. Das ist Absicht: Ohne Anmeldefelder meldet deliver an App Review,
dass kein Konto nötig sei. Die Pipeline gibt die Secrets nur einer Einreichung
mit, liest sie einmal und entfernt sie danach aus der Umgebung des Builds.

Zugangsdaten, die Adresse des Prüfservers und die Telefonnummer gehören nie in
`fastlane/metadata`. Das Repository ist öffentlich.

## Apple

Automatisch mit jedem „Publish (button)“:

- **Review-Hinweise** aus `ios/fastlane/metadata/review_information/notes.txt`
  (macOS: dieselbe Datei unter `macos/`). Die Release-Lane setzt die Adresse
  des Prüfservers für `{{REVIEW_SERVER}}` ein, das Mitglied in die
  Anmeldefelder und die Telefonnummer in die Kontaktdaten, und hängt das
  Moderationskonto an die Hinweise an.
- **Altersfragen** aus `ios/fastlane/age_rating.json` (macOS ebenso): User
  Generated Content ja, Messaging and Chat ja, Unrestricted Web Access nein.
  Alle anderen Antworten bleiben, wie App Store Connect sie hat. Social Media
  kennt die API nicht als eigene Frage; in App Store Connect auf Nein lassen.
  Die errechnete Altersstufe bleibt: Inhalte von Nutzern und Nachrichten heben
  sie allein nicht an.

Von Hand:

- **Bildschirmaufnahme** auf einem iPhone: App-Bedingungen vor der Anmeldung,
  Melden, Blockieren. In App Store Connect unter App Review, Anhang hochladen.

## Google Play (Play Console, App-Inhalte)

- **App-Zugriff:** „Alle oder einige Funktionen sind eingeschränkt“. Zwei
  Einträge, je mit Benutzername und Passwort eines Prüfkontos, und dazu:

  `REVIEW_SERVER` durch die Adresse des Prüfservers ersetzen:

  ```text
  Hinata is the app for a self-hosted server. On "Connect to your server", enter
  REVIEW_SERVER, tap Connect and sign in. Sign in with Google: use your own Google
  account, it joins the demo organization without approval. Settings: the gear
  icon at the top (on tablets: the profile picture menu). Delete an account under
  Settings, Danger zone, Delete account. Report: "Report …" in the menu of an
  issue, comment, file or person. Block: "Block person" in the menu of a comment.
  House rules and contact: Settings, Help and contact. Moderation: moderator
  account, Settings, Moderation. Demo data resets every night.
  ```

- **Altersfreigabe (IARC):** Fragebogen neu ausfüllen. „Können Nutzer
  miteinander interagieren oder Inhalte austauschen?“: Ja. Sonst wie bisher.
- **Datensicherheit:** keine neue Erhebung durch die App. Meldungen,
  Widersprüche und Blockierungen gehen an den Server der Organisation, wie
  Kommentare und Dateien schon. Prüfen, dass „Andere nutzergenerierte Inhalte“
  angegeben ist.
- **Kontolöschung:** Link auf
  `https://hinata.ahmadre.com/en/guide-account.html#delete-your-account-art-17`.

## Microsoft Store

- **Zertifizierungsnotiz** steht in `windows/store/captions.json`
  (`notesForCertification`): wo Hausregeln, Melden, Blockieren und Kontakt
  liegen. Prüfserver und Prüfkonten trägt man im Partner Center von Hand ein,
  nie in diese Datei. Actions, „Windows listing (screenshots)“ schiebt sie in die offene
  Einreichung, auch wenn die Bilder gleich bleiben.
- Das Skript ersetzt den Absatz, den ein früherer Lauf eingetragen hat (er
  beginnt mit demselben ersten Satz wie die Notiz in `captions.json`). Alle
  anderen Absätze, also Prüfserver und Prüfkonten von Hand, bleiben stehen.
  Partner Center nimmt höchstens 2000 Zeichen; wird es länger, bricht das
  Skript vor dem Senden ab und nennt die Länge.
