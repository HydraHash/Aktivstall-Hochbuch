# Backend v2 Spezifikation — Abäppeldienst (`/v2/duties`)

Diese Spezifikation beschreibt die erforderliche Datenbanktabelle, das Routing und die REST-Endpunkte im **Aktivstall Backend v2** (PHP 8.x + MySQL/MariaDB via PDO), damit der neue **Abäppeldienst**-Kalender in der Flutter-App (`lib/screens/abaeppeldienst_screen.dart`, `lib/models/duty.dart`, `lib/services/api_service.dart`) direkt funktioniert.

Alle Endpunkte folgen dem bestehenden **v2-Architekturstandard** aus [README_Backend.md](README_Backend.md):
- Einheitlicher Response-Envelope über `lib/response_v2.php` (`jsonSuccess()` / `jsonError()` mit `success`, `code`, `message`, `data`)
- Authentifizierung über `requireAuth()` aus `lib/auth_v2.php` (Bearer-JWT, HTTP `401` mit `token_missing` / `token_expired` / `token_invalid`)
- Zeitzone: `Europe/Berlin`

---

## 1. Datenbank-Schema (`CREATE TABLE IF NOT EXISTS`)

Analog zu `refresh_tokens` / `password_resets` automatisch in `routes/duties_v2.php` anlegen:

```sql
CREATE TABLE IF NOT EXISTS duties (
    id             INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    duty_date      DATE         NOT NULL,
    user_id        INT          NOT NULL,
    name           VARCHAR(120) NOT NULL,
    initials       VARCHAR(4)   NOT NULL,
    estimated_time TIME         NULL DEFAULT NULL,
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_duty_date (duty_date),
    KEY idx_duties_user_id (user_id),
    CONSTRAINT fk_duties_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
```

> **Hinweis Migration bei bereits bestehender `duties`-Tabelle:**
> Falls die Tabelle bereits ohne `estimated_time` angelegt wurde, beim Setup über `INFORMATION_SCHEMA.COLUMNS` prüfen und ggf. ergänzen:
> ```sql
> ALTER TABLE duties ADD COLUMN estimated_time TIME NULL DEFAULT NULL AFTER initials;
> ```

> **Hinweis zum `UNIQUE KEY uq_duty_date (duty_date)`:**
> Erzwingt atomar auf Datenbankebene, dass pro Tag **genau eine Person** den Abäppeldienst exklusiv übernehmen kann. Tritt bei `INSERT` ein `PDOException` mit `SQLSTATE 23000` (Duplicate Entry) auf, liefert der Endpunkt HTTP `409` (`code: "duty_already_claimed"`).
>
> *(Falls `users.id` in der bestehenden DB `INT UNSIGNED` ist, `user_id` entsprechend als `INT UNSIGNED` definieren, damit der Foreign Key kompatibel ist.)*

---

## 2. Routing (`routes.php`)

Neue Routen im zentralen Dispatcher `routes.php` auf die neue Controller-Datei `routes/duties_v2.php` weiterleiten:

| HTTP-Methode | Pfad | Ziel |
| :--- | :--- | :--- |
| `GET` | `/v2/duties` | `routes/duties_v2.php` (Monatsabfrage per `?month=YYYY-MM`) |
| `POST` | `/v2/duties` | `routes/duties_v2.php` (Tag übernehmen) |
| `DELETE` | `/v2/duties/delete/{id}` | `routes/duties_v2.php` (Eigenen Dienst abgeben) |

> **Hinweis `.htaccess`:** Wie bei `bookings_v2.php` sollte `duties_v2.php` Query-Parameter (`month`) neben `$_GET['month']` per Fallback aus `$_SERVER['REQUEST_URI']` parsen können.

---

## 3. Standard-Objektformat (`Duty`)

Jedes zurückgegebene Duty-Objekt (in `GET /v2/duties` als Array und in `POST /v2/duties` als Einzelobjekt) hat folgendes Schema:

```json
{
  "id": 12,
  "duty_date": "2026-11-30",
  "user_id": 5,
  "name": "Lisa Klein",
  "initials": "LK",
  "estimated_time": "16:30",
  "is_own": true
}
```

| Feld | Typ | Beschreibung |
| :--- | :--- | :--- |
| `id` | `int` | Primärschlüssel aus `duties.id` |
| `duty_date` | `string` | Datum im Format `YYYY-MM-DD` (ohne Uhrzeit) |
| `user_id` | `int` | Eigentümer (`duties.user_id`) |
| `name` | `string` | Anzeigename der Person (z. B. `"Lisa Klein"`) |
| `initials` | `string` | 2-Zeichen-Kürzel für die Kalenderzelle (z. B. `"LK"`, Großbuchstaben, UTF-8-fähig via `mb_substr`/`mb_strtoupper`) |
| `estimated_time` | `string\|null` | Ungefähre Uhrzeit im Format `HH:mm` (z. B. `"16:30"`, in MySQL `TIME` als `substr($row['estimated_time'], 0, 5)` formatiert). Bei neuen Einträgen immer gesetzt (`null` nur für ggf. ältere Bestandsdaten) |
| `is_own` | `bool` | Serverseitig berechnet: `((int)$row['user_id'] === (int)$authUserId)` |

---

## 4. Endpunkt-Referenz (`routes/duties_v2.php`)

### 4.1 `GET /v2/duties?month=YYYY-MM` — Dienste eines Monats & zuletzt genutzten Namen abrufen
- **Auth:** `requireAuth()` erforderlich (`$authUserId`).
- **Query-Parameter:**
  - `month` (optional, Format `YYYY-MM`, z. B. `2026-11`; Default: aktueller Monat in `Europe/Berlin`).
  - Ungültiges Format (nicht `^\d{4}-(0[1-9]|1[0-2])$`) → HTTP `400`, `code: "duty_invalid_month"`, `message: "Ungültiger Monat (Format YYYY-MM erwartet)."`.
- **SQL-Abfragen:**
  1. **Monatsdaten:** Alle Zeilen zwischen dem ersten und letzten Tag des Monats (`duty_date BETWEEN :startDate AND :endDate ORDER BY duty_date ASC`).
  2. **Zuletzt genutzter Name (`last_used_name`) für den angemeldeten Benutzer (`$authUserId`):**
     ```sql
     SELECT name
     FROM duties
     WHERE user_id = :user_id
     ORDER BY created_at DESC, id DESC
     LIMIT 1
     ```
     Gibt den zuletzt verwendeten Namen als String zurück (oder `null`, falls dieser Benutzer noch keinen Dienst angelegt hat). Die Flutter-App befüllt damit automatisch das Namensfeld beim Übernehmen eines neuen Tages.
- **Erfolg (`200 OK`):**
  ```json
  {
    "success": true,
    "code": "duties_loaded",
    "message": "Abäppeldienst geladen.",
    "data": {
      "duties": [
        {
          "id": 12,
          "duty_date": "2026-11-04",
          "user_id": 5,
          "name": "Lisa Klein",
          "initials": "LK",
          "estimated_time": "16:30",
          "is_own": true
        },
        {
          "id": 13,
          "duty_date": "2026-11-06",
          "user_id": 8,
          "name": "Markus Schulz",
          "initials": "MS",
          "estimated_time": "17:00",
          "is_own": false
        }
      ],
      "last_used_name": "Lisa Klein"
    }
  }
  ```

---

### 4.2 `POST /v2/duties` — Tag exklusiv übernehmen
- **Auth:** `requireAuth()` erforderlich (`$authUserId`).
- **Request-Body (JSON):**
  ```json
  {
    "duty_date": "2026-11-30",
    "name": "Lisa Klein",
    "initials": "LK",
    "estimated_time": "16:30"
  }
  ```
- **Validierung & Geschäftsregeln:**
  1. `duty_date`: Pflichtfeld, gültiges Datum im Format `YYYY-MM-DD` (mit `DateTime::createFromFormat('Y-m-d', ...)` prüfen). Sonst HTTP `400`, `code: "duty_invalid_input"`.
  2. **Keine Vergangenheit:** `duty_date` darf nicht vor dem heutigen Datum (`(new DateTimeImmutable('today', new DateTimeZone('Europe/Berlin')))->format('Y-m-d')`) liegen. Sonst HTTP `400`, `code: "duty_past_date"`, `message: "Vergangene Tage können nicht gebucht werden."`.
  3. `name`: Pflichtfeld (getrimmt, 1–120 Zeichen). Sonst HTTP `400`, `code: "duty_invalid_input"`, `message: "Bitte einen Namen angeben."`.
  4. `initials`: Optional (1–2 Zeichen, `mb_strtoupper`). Wenn leer/fehlend, serverseitig aus `name` erzeugen (Anfangsbuchstaben des ersten und letzten Wortes; bei einem Wort erste 2 Buchstaben, UTF-8-sicher mit `mb_substr`).
  5. `estimated_time`: **Pflichtfeld** (`string`, Format `HH:mm`, `^([01]\d|2[0-3]):[0-5]\d$`, im Frontend direkt über das Zeitrad `06:00`–`22:00` in 15-Minuten-Schritten wählbar). Wenn leer/fehlend oder ungültig → HTTP `400`, `code: "duty_invalid_input"`, `message: "Bitte eine gültige Uhrzeit angeben (Format HH:mm)."`.
  6. **Exklusivität (`409 Conflict`):** Bei bestehendem Eintrag für `duty_date` (oder `PDOException` Code `23000`) → HTTP `409`, `code: "duty_already_claimed"`, `message: "Dieser Tag wurde bereits von jemand anderem übernommen."`.
- **Erfolg (`201 Created`):**
  ```json
  {
    "success": true,
    "code": "duty_created",
    "message": "Abäppeldienst erfolgreich übernommen.",
    "data": {
      "id": 14,
      "duty_date": "2026-11-30",
      "user_id": 5,
      "name": "Lisa Klein",
      "initials": "LK",
      "estimated_time": "16:30",
      "is_own": true
    }
  }
  ```

---

### 4.3 `DELETE /v2/duties/delete/{id}` — Eigenen Dienst wieder freigeben
- **Auth:** `requireAuth()` erforderlich (`$authUserId`).
- **Pfad-Parameter:** `{id}` (positive Ganzzahl).
- **Validierung & Geschäftsregeln:**
  1. Datensatz mit `id` nicht gefunden → HTTP `404`, `code: "duty_not_found"`, `message: "Abäppeldienst nicht gefunden."`.
  2. `(int)$row['user_id'] !== (int)$authUserId` → HTTP `403`, `code: "duty_forbidden"`, `message: "Du kannst nur deinen eigenen Abäppeldienst abgeben."`.
  3. `duty_date < today (Europe/Berlin)` → HTTP `400`, `code: "duty_past_date"`, `message: "Vergangene Dienste können nicht mehr abgegeben werden."`.
- **Erfolg (`200 OK`):**
  ```json
  {
    "success": true,
    "code": "duty_deleted",
    "message": "Abäppeldienst erfolgreich abgegeben.",
    "data": null
  }
  ```

---

## 5. Zuordnung im Flutter-Frontend

| Frontend-Datei | Aufgabe |
| :--- | :--- |
| [lib/models/duty.dart](lib/models/duty.dart) | Datenmodell `Duty` + `computeDutyInitials()` (2-Buchstaben-Kürzel) |
| [lib/services/api_service.dart](lib/services/api_service.dart) | `getDutiesForMonth()`, `claimDuty()`, `deleteDuty()` inkl. Bearer-Auth, `401`-Refresh & Stale-Keep-Alive-Retry |
| [lib/screens/abaeppeldienst_screen.dart](lib/screens/abaeppeldienst_screen.dart) | Monatskalender (Option 2) mit kompakten Zellen, 2-Buchstaben-Kürzeln, `Heute`-Button und Aktionskarte |
| [lib/widgets/app_drawer.dart](lib/widgets/app_drawer.dart) | Menüeintrag `"Abäppeldienst"` im Hauptmenü |
| [lib/utils/app_feedback.dart](lib/utils/app_feedback.dart) | Fehler-Mapping & Konfliktdialog für `duty_already_claimed` / `duty_past_date` |
