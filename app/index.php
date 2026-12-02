<?php
require_once __DIR__ . '/auth.php';
vereisHr();
$_SESSION['formulier'] ??= bin2hex(random_bytes(24));
$melding = '';
$bevestiging = $_SESSION['bevestiging'] ?? null;
$labels = [
    'voornaam' => 'Voornaam',
    'achternaam' => 'Achternaam',
    'email' => 'E-mailadres',
    'startdatum' => 'Startdatum',
    'functie' => 'Functie',
];
$functies = ['HR medewerker', 'IT medewerker', 'Financieel medewerker'];
$gegevens = array_fill_keys(array_keys($labels), '');
$fouten = [];
$ingediend = $_SERVER['REQUEST_METHOD'] === 'POST';

function tekst(string $waarde): string
{
    return htmlspecialchars($waarde, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

if ($ingediend) {
    foreach ($labels as $veld => $label) {
        $invoer = $_POST[$veld] ?? '';
        $gegevens[$veld] = is_string($invoer) ? trim($invoer) : '';
    }

    foreach (['voornaam', 'achternaam'] as $veld) {
        if ($gegevens[$veld] === '') {
            $fouten[$veld] = "Vul de $veld in.";
        }
    }

    if (strlen($gegevens['email']) > 254 || !filter_var($gegevens['email'], FILTER_VALIDATE_EMAIL)) {
        $fouten['email'] = 'Vul een geldig e-mailadres in voor de uitnodiging.';
    }
    $datum = $gegevens['startdatum'];
    if ($datum === '') {
        $fouten['startdatum'] = 'Selecteer een startdatum.';
    } elseif (!preg_match('/^(\d{4})-(\d{2})-(\d{2})$/D', $datum, $delen)
        || !checkdate((int) $delen[2], (int) $delen[3], (int) $delen[1])) {
        $fouten['startdatum'] = 'Vul een geldige startdatum in.';
    }

    if (!in_array($gegevens['functie'], $functies, true)) {
        $fouten['functie'] = 'Selecteer een functie uit de lijst.';
    }
}

if ($ingediend) {
    $token = $_POST['formulier'] ?? '';
    if (is_string($token) && $bevestiging && hash_equals($bevestiging['token'], $token)) {
        header('Location: ./?ingediend=1', true, 303);
        exit;
    }
    if (!is_string($token) || !hash_equals($_SESSION['formulier'], $token)) {
        $melding = 'Het formulier is verlopen. Controleer de gegevens en dien opnieuw in.';
    }
    foreach (['voornaam', 'achternaam'] as $veld) {
        if (preg_match('/^.{101}/us', $gegevens[$veld])) {
            $fouten[$veld] = 'Gebruik maximaal 100 tekens.';
        }
    }
    if ($melding === '' && $fouten === []) {
        try {
            $db = database();
            $sql = 'INSERT INTO aanvragen (voornaam, achternaam, email, startdatum, functie)
                    VALUES (:voornaam, :achternaam, :email, :startdatum, :functie)';
            $db->prepare($sql)->execute($gegevens);
            $_SESSION['bevestiging'] = [
                'nummer' => sprintf('HR-%s-%03d', gmdate('Y'), $db->lastInsertId()),
                'gegevens' => $gegevens,
                'token' => $token,
            ];
            unset($_SESSION['formulier']);
            header('Location: ./?ingediend=1', true, 303);
            exit;
        } catch (PDOException $e) {
            error_log('Opslaan HR-aanvraag mislukt. SQLSTATE: ' . $e->getCode());
            $melding = 'Opslaan is mislukt. Probeer het opnieuw.';
        }
    }
}
$geldig = !$ingediend && isset($_GET['ingediend']) && $bevestiging !== null;
if ($geldig) {
    $gegevens = $bevestiging['gegevens'];
}
function database(): PDO
{
    return new PDO('mysql:host=mysql;dbname=hr_portaal;charset=utf8mb4', 'hr_app', getenv('DB_PASSWORD'), [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);
}

$overzicht = $_SERVER['REQUEST_METHOD'] === 'GET' && ($_GET['pagina'] ?? '') === 'aanvragen';
$afmelden = $_SERVER['REQUEST_METHOD'] === 'GET' && ($_GET['pagina'] ?? '') === 'afmelden';
$lijst = $overzicht || $afmelden;
$zoek = is_string($_GET['zoek'] ?? null) ? trim($_GET['zoek']) : '';
if (strlen($zoek) > 200) {
    $zoek = '';
    $melding = 'Gebruik maximaal 200 tekens om op naam te zoeken.';
}
if ($lijst) {
    $utc = new DateTimeZone('UTC');
    $amsterdam = new DateTimeZone('Europe/Amsterdam');
    try {
        $db = database();
        $db->exec("SET time_zone = '+00:00'");
        $sql =
            'SELECT id, aangemaakt_op, YEAR(aangemaakt_op) AS jaar, voornaam, achternaam, functie, status, ec2_instance_id,
                    (SELECT o.status FROM offboarding o WHERE o.aanvraag_id=aanvragen.id) AS offboarding_status
             FROM aanvragen';
        $parameters = [];
        if ($afmelden) {
            $sql .= " WHERE functie IN ('IT medewerker','Financieel medewerker') AND status='Afgerond'
                AND ec2_instance_id IS NOT NULL AND medewerker_cognito_sub IS NOT NULL";
            if ($zoek !== '') {
                $sql .= " AND LOCATE(:zoek, CONCAT_WS(' ', voornaam, achternaam)) > 0";
                $parameters['zoek'] = $zoek;
            }
        }
        $sql .= ' ORDER BY aangemaakt_op DESC, id DESC';
        $query = $db->prepare($sql);
        $query->execute($parameters);
        $aanvragen = $query->fetchAll(PDO::FETCH_ASSOC);
    } catch (PDOException $e) {
        error_log('Aanvragen ophalen mislukt. SQLSTATE: ' . $e->getCode());
        $melding = 'Het ophalen van de aanvragen is mislukt. Probeer het opnieuw.';
    }
}
$eersteFout = array_key_first($fouten);
?>
<!doctype html>
<html lang="nl">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title><?= $afmelden ? 'Medewerker afmelden' : ($overzicht ? 'Aanvragen' : 'Nieuwe medewerker aanmelden') ?> | HR-portaal</title>
    <style>
* { box-sizing:border-box }
body { margin:0; background:#f5f6f9; color:#192f52; font:14px/1.5 "Segoe UI",Arial,sans-serif }
aside { position:fixed; inset:0 auto 0 0; width:17.25%; border-right:1px solid #dfe5ee; background:white; padding:26px 10px; display:flex; flex-direction:column }
.brand { margin-left:12px; font-size:22px; font-weight:750; line-height:1.2 }
.brand small, .navtitle { display:block; color:#586d89; font-weight:600; font-size:10px; letter-spacing:2px }
.navtitle { margin:50px 12px 12px }
nav a, nav span { display:flex; align-items:center; gap:10px; color:#485d79; padding:12px; text-decoration:none }
nav a[aria-current] { color:#205bd5; font-weight:600; background:#ebf2ff; border-radius:6px; position:relative }
nav a[aria-current]::before { content:""; position:absolute; left:0; top:25%; height:50%; width:3px; background:#2563eb }
nav b { font-size:20px }
aside footer { margin:auto 12px 4px; font-size:12px; color:#586d89 }
main { margin-left:17.25%; padding:3vh 4.8vw 32px }
.top { display:flex; justify-content:space-between; color:#556984; font-size:12px; margin-bottom:6vh }
h1 { margin:0; font-size:clamp(24px,2.45vw,36px); line-height:1.25 }
.intro { color:#546781; margin:9px 0 22px }
article { width:min(100%,59vw,840px); border:1px solid #d9e0eb; border-radius:10px; padding:clamp(20px,2.4vw,36px); background:white }
.note,.hulp { color:#556984; font-size:13px }
.note { margin:0 0 22px }
fieldset { margin:0 0 22px; padding:0 0 22px; border:0; border-bottom:1px solid #dfe5ee; min-width:0 }
legend { font-size:18px; font-weight:700; margin-bottom:18px; padding:0 }
.namen { display:grid; grid-template-columns:1fr 1fr; gap:22px }
label,dt { display:block; font-weight:600; margin-bottom:6px }
input,select { width:100%; height:44px; border:1px solid #adbbcf; border-radius:6px; padding:0 12px; font:inherit; color:#192f52; background:white }
input::placeholder,select:has(option[value=""]:checked) { color:#596d87 }
.datum { margin-top:18px }
input[type=date] { width:calc(50% - 11px) }
.hulp { margin:6px 0 0 }
.acties { display:flex; gap:10px }
button,.acties a { display:inline-block; padding:11px 18px; border-radius:6px; font:600 14px/20px "Segoe UI",sans-serif; cursor:pointer }
button { background:#205bd5; color:white; border:1px solid #205bd5 }
.acties a { color:#263a58; border:1px solid #d7dfeb; text-decoration:none }
.fout { color:#a1222f; margin:4px 0 }
[aria-invalid=true] { border-color:#a1222f }
:focus-visible { outline:3px solid #4c82df; outline-offset:2px }
dd { margin:0 0 12px }
@media(max-width:720px) {
aside { position:static; width:100%; padding:12px 16px; gap:12px }
.brand { margin:0 }
nav { display:flex; flex-wrap:wrap }
.navtitle,aside footer { display:none }
main { margin:0; padding:18px 16px }
.top { margin-bottom:24px; gap:12px }
article,input[type=date] { width:100% }
.namen { grid-template-columns:1fr; gap:16px }
}
.overzicht { width:100%; max-width:1100px; overflow-x:auto; margin-top:20px }
table { width:100%; border-collapse:collapse; text-align:left }
th,td { padding:12px 10px; border-bottom:1px solid #dfe5ee }
th { color:#425873; background:#f5f7fb }
</style>
</head>
<body>
<aside>
<div class="brand">Innovatech<small>SOLUTIONS</small></div>
<p class="navtitle">HR-PORTAAL</p>
<nav aria-label="Hoofdnavigatie">
    <a href="?pagina=aanvragen" <?= $overzicht ? 'aria-current="page"' : '' ?>><b aria-hidden="true">&#9636;</b>Aanvragen</a>
    <a href="./" <?= !$lijst ? 'aria-current="page"' : '' ?>><b aria-hidden="true">+</b>Nieuwe medewerker aanmelden</a>
    <a href="?pagina=afmelden" <?= $afmelden ? 'aria-current="page"' : '' ?>>Medewerker afmelden</a>
</nav>
<footer>Innovatech Solutions<br>Intern HR-portaal</footer>
</aside>
<main>
<div class="top"><span>HR-portaal &nbsp;/&nbsp; <?= $afmelden ? 'Medewerker afmelden' : ($overzicht ? 'Aanvragen' : 'Nieuwe medewerker') ?></span><?php accountMenu(); ?></div>
<h1><?= $afmelden ? 'Medewerker afmelden' : ($overzicht ? 'Eerdere aanvragen' : 'Nieuwe medewerker aanmelden') ?></h1>
<?php if (!$lijst): ?><p class="intro">Vul de gegevens van de nieuwe collega in om de aanvraag in te dienen.</p><?php endif; ?>
<article class="<?= $lijst ? 'overzicht' : '' ?>">
<?php if ($afmelden): ?>
    <form method="get" role="search">
        <input type="hidden" name="pagina" value="afmelden">
        <label for="zoek">Zoek op naam</label>
        <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin-bottom:24px">
            <input id="zoek" name="zoek" type="search" maxlength="200" value="<?= tekst($zoek) ?>" placeholder="Voornaam of achternaam" style="width:min(100%,400px)">
            <button type="submit">Zoeken</button>
            <?php if ($zoek !== ''): ?><a href="?pagina=afmelden">Alle medewerkers</a><?php endif; ?>
        </div>
    </form>
    <?php if ($melding !== ''): ?>
        <p role="alert"><?= tekst($melding) ?></p>
    <?php elseif (!$aanvragen): ?>
        <p><?= $zoek !== '' ? 'Geen medewerkers gevonden voor deze naam.' : 'Er zijn nog geen medewerkers met een gekoppeld account en een afgeronde werkplek.' ?></p>
    <?php else: ?>
        <table aria-label="Medewerkers afmelden">
            <thead><tr><th>Medewerker</th><th>Functie</th><th>Aanvraagnummer</th><th>Status</th><th>Actie</th></tr></thead>
            <tbody>
            <?php foreach ($aanvragen as $rij): ?>
                <?php $status = $rij['offboarding_status']; ?>
                <tr>
                    <td><?= tekst($rij['voornaam'] . ' ' . $rij['achternaam']) ?></td>
                    <td><?= tekst($rij['functie']) ?></td>
                    <td><?= sprintf('HR-%04d-%03d', $rij['jaar'], $rij['id']) ?></td>
                    <td><?= tekst($status === 'Uit dienst' ? 'Afgerond' : ($status ?? 'Actief')) ?></td>
                    <td><a href="offboarding.php?id=<?= (int) $rij['id'] ?>"><?= $status === null ? 'Medewerker afmelden' : 'Bekijk voortgang' ?></a></td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    <?php endif; ?>
<?php elseif ($overzicht): ?>
    <?php if ($melding !== ''): ?>
        <p role="alert"><?= tekst($melding) ?></p>
    <?php elseif (!$aanvragen): ?>
        <p>Er zijn nog geen aanvragen.</p>
    <?php else: ?>
        <table aria-label="Ingediende aanvragen">
            <thead><tr><th>Aanvraagnummer</th><th>Aangevraagd op</th><th>Medewerker</th><th>Functie</th><th>Status</th><th>EC2-instance-ID</th></tr></thead>
            <tbody>
            <?php foreach ($aanvragen as $rij): ?>
                <tr>
                    <td><?= sprintf('HR-%04d-%03d', $rij['jaar'], $rij['id']) ?></td>
                    <td><?= (new DateTimeImmutable($rij['aangemaakt_op'], $utc))->setTimezone($amsterdam)->format('d-m-Y H:i') ?></td>
                    <td><?= tekst($rij['voornaam'] . ' ' . $rij['achternaam']) ?></td>
                    <td><?= tekst($rij['functie']) ?></td>
                    <td><?= tekst($rij['status']) ?></td>
                    <td><?= tekst($rij['ec2_instance_id'] ?? 'Nog niet gekoppeld') ?></td>
                </tr>
            <?php endforeach; ?>
            </tbody>
        </table>
    <?php endif; ?>
<?php elseif ($geldig): ?>
    <h2>Aanvraag ingediend</h2>
    <p>Aanvraagnummer <strong><?= tekst($bevestiging['nummer']) ?></strong> &middot; Status: Aangevraagd</p>
    <dl>
        <?php foreach ($labels as $veld => $label): ?>
            <dt><?= tekst($label) ?></dt>
            <dd><?= tekst($gegevens[$veld]) ?></dd>
        <?php endforeach; ?>
    </dl>
    <a href="?pagina=aanvragen">Bekijk aanvragen</a>
<?php else: ?>
    <p class="note">Alle velden zijn verplicht.</p>

    <?php if ($melding !== ''): ?><p class="fout" role="alert"><?= tekst($melding) ?></p><?php endif; ?>
    <form method="post" novalidate>
        <input type="hidden" name="formulier" value="<?= tekst($_SESSION['formulier']) ?>">
        <fieldset>
            <legend>1. Persoonsgegevens</legend>
            <div class="namen">
                <?php foreach (['voornaam', 'achternaam'] as $veld): ?>
                    <div>
                        <label for="<?= $veld ?>"><?= tekst($labels[$veld]) ?></label>
                        <input id="<?= $veld ?>" name="<?= $veld ?>" placeholder="<?= $veld === 'voornaam' ? 'Bijv. Cas' : 'Bijv. Derksen' ?>" required
                               value="<?= tekst($gegevens[$veld]) ?>"
                               <?= isset($fouten[$veld]) ? 'aria-invalid="true" aria-describedby="fout-' . $veld . '"' : '' ?>
                               <?= $eersteFout === $veld ? 'autofocus' : '' ?>>
                        <?php if (isset($fouten[$veld])): ?>
                            <p class="fout" id="fout-<?= $veld ?>"><?= tekst($fouten[$veld]) ?></p>
                        <?php endif; ?>
                    </div>
                <?php endforeach; ?>
            </div>

            <label for="email">E-mailadres voor de uitnodiging</label>
            <input type="email" id="email" name="email" maxlength="254" required
                   value="<?= tekst($gegevens['email']) ?>"
                   <?= isset($fouten['email']) ? 'aria-invalid="true" aria-describedby="fout-email"' : '' ?>>
            <?php if (isset($fouten['email'])): ?>
                <p class="fout" id="fout-email"><?= tekst($fouten['email']) ?></p>
            <?php endif; ?>

            <label class="datum" for="startdatum">Startdatum</label>
            <input type="date" id="startdatum" name="startdatum" required
                   value="<?= tekst($gegevens['startdatum']) ?>"
                   <?= isset($fouten['startdatum']) ? 'aria-invalid="true" aria-describedby="fout-datum"' : '' ?>
                   <?= $eersteFout === 'startdatum' ? 'autofocus' : '' ?>>
            <?php if (isset($fouten['startdatum'])): ?>
                <p class="fout" id="fout-datum"><?= tekst($fouten['startdatum']) ?></p>
            <?php endif; ?>
        </fieldset>

        <fieldset>
            <legend>2. Functie en toegang</legend>
            <label for="functie">Functie</label>
            <select id="functie" name="functie" required
                    aria-describedby="functie-hulp<?= isset($fouten['functie']) ? ' fout-functie' : '' ?>"
                    <?= isset($fouten['functie']) ? 'aria-invalid="true"' : '' ?>
                    <?= $eersteFout === 'functie' ? 'autofocus' : '' ?>>
                <option value="">Selecteer een functie</option>
                <?php foreach ($functies as $functie): ?>
                    <option value="<?= tekst($functie) ?>" <?= $gegevens['functie'] === $functie ? 'selected' : '' ?>>
                        <?= tekst($functie) ?>
                    </option>
                <?php endforeach; ?>
            </select>
            <?php if (isset($fouten['functie'])): ?>
                <p class="fout" id="fout-functie"><?= tekst($fouten['functie']) ?></p>
            <?php endif; ?>
            <p class="hulp" id="functie-hulp">De functie bepaalt welke applicaties en toegangsrechten de medewerker krijgt.</p>
        </fieldset>

        <div class="acties">
            <button type="submit">Aanvraag indienen</button>
            <a href="./">Annuleren</a>
        </div>
    </form>
<?php endif; ?>
</article>
</main>
</body>
</html>
