<?php
require_once __DIR__ . '/auth.php';
vereisHr();
$_SESSION['offboarding_token'] ??= bin2hex(random_bytes(32));
function tekst(string $waarde): string {
    return htmlspecialchars($waarde, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}
$id = filter_input(INPUT_GET, 'id', FILTER_VALIDATE_INT, ['options' => ['min_range' => 1]]);
if (!$id) { http_response_code(400); exit('Ongeldig aanvraagnummer.'); }
$melding = '';
try {
    $db = new PDO('mysql:host=mysql;dbname=hr_portaal;charset=utf8mb4', 'hr_app', getenv('DB_PASSWORD'), [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);
    $db->exec("SET time_zone = '+00:00'");
    $query = $db->prepare('SELECT a.*, YEAR(a.aangemaakt_op) AS jaar, o.status AS offboarding_status,
        o.aangevraagd_door, o.aangevraagd_op, o.cognito_op, o.guacamole_op, o.stop_op, o.afgerond_op, o.fout
        FROM aanvragen a LEFT JOIN offboarding o ON o.aanvraag_id=a.id WHERE a.id=?');
    $query->execute([$id]);
    $aanvraag = $query->fetch(PDO::FETCH_ASSOC);
    if (!$aanvraag) { http_response_code(404); exit('Aanvraag niet gevonden.'); }
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $token = $_POST['token'] ?? '';
        if (!is_string($token) || !hash_equals($_SESSION['offboarding_token'], $token)) {
            http_response_code(403); exit('Ongeldige bevestiging. Open deze pagina opnieuw.');
        }
        if (($_POST['bevestiging'] ?? '') !== 'uitdienst') {
            http_response_code(400); exit('Bevestig de uitdiensttreding.');
        }
        $actor = $_SESSION['gebruiker'] ?? '';
        if (!is_string($actor) || $actor === '' || strlen($actor) > 255) {
            http_response_code(401); exit('Log opnieuw in.');
        }
        $ins = $db->prepare("INSERT INTO offboarding
            (aanvraag_id, instance_id, cognito_sub, aangevraagd_door)
            SELECT id, ec2_instance_id, medewerker_cognito_sub, ? FROM aanvragen
            WHERE id=? AND functie IN ('IT medewerker','Financieel medewerker') AND status='Afgerond'
            AND ec2_instance_id IS NOT NULL AND medewerker_cognito_sub IS NOT NULL
            ON DUPLICATE KEY UPDATE aanvraag_id=VALUES(aanvraag_id)");
        $ins->execute([$actor, $id]);
        header('Location: offboarding.php?id=' . $id, true, 303);
        exit;
    }
} catch (PDOException $e) {
    error_log('Offboardingdatabase mislukt. SQLSTATE ' . $e->getCode());
    http_response_code(503); exit('De gegevens kunnen nu niet worden opgehaald. Probeer het opnieuw.');
}
$nummer = sprintf('HR-%04d-%03d', $aanvraag['jaar'], $aanvraag['id']);
$mogelijk = $aanvraag['status'] === 'Afgerond' && in_array($aanvraag['functie'], ['IT medewerker','Financieel medewerker'], true)
    && $aanvraag['ec2_instance_id'] && $aanvraag['medewerker_cognito_sub'];
$zone = new DateTimeZone('Europe/Amsterdam');
function lokaal(string $datum, DateTimeZone $zone): string {
    return (new DateTimeImmutable($datum, new DateTimeZone('UTC')))->setTimezone($zone)->format('d-m-Y H:i:s');
}
?>
<!doctype html>
<html lang="nl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Uitdiensttreding <?= tekst($nummer) ?></title>
<style>body{font:16px system-ui;color:#24374b;max-width:860px;margin:40px auto;padding:0 20px;line-height:1.6}header{display:flex;justify-content:flex-end}button{padding:10px 18px;font:inherit;cursor:pointer}dt{font-weight:600;margin-top:12px}dd{margin-left:0}label{display:block;margin:20px 0}</style>
</head><body><header><?php accountMenu(); ?></header>
<p><a href="./?pagina=afmelden">Terug naar medewerker afmelden</a></p>
<h1>Medewerker afmelden</h1>
<p><?= tekst($aanvraag['voornaam'] . ' ' . $aanvraag['achternaam']) ?> &middot; <?= tekst($nummer) ?></p>
<?php if ($aanvraag['offboarding_status'] !== null): ?>
    <h2><?= tekst($aanvraag['offboarding_status'] === 'Uit dienst' ? 'Afgerond' : $aanvraag['offboarding_status']) ?></h2>
    <p>Vernieuw deze pagina om de voortgang te bekijken.</p>
    <dl>
        <dt>Aangevraagd door</dt><dd><?= tekst($aanvraag['aangevraagd_door']) ?></dd>
        <?php foreach (['aangevraagd_op'=>'Aangevraagd', 'cognito_op'=>'Cognito-account geblokkeerd en tokens ingetrokken',
            'guacamole_op'=>'Guacamole-toegang ingetrokken', 'stop_op'=>'Stopopdracht verstuurd', 'afgerond_op'=>'Werkplek gestopt en uitdiensttreding afgerond'] as $veld=>$label): ?>
            <dt><?= tekst($label) ?></dt><dd><?= $aanvraag[$veld] ? tekst(lokaal($aanvraag[$veld], $zone)) : 'In afwachting' ?></dd>
        <?php endforeach; ?>
    </dl>
    <?php if ($aanvraag['fout']): ?><p role="alert"><?= tekst($aanvraag['fout']) ?> De verwerking probeert het opnieuw.</p><?php endif; ?>
<?php elseif ($mogelijk): ?>
    <p>Na bevestiging wordt het medewerkersaccount geblokkeerd, de Guacamole-toegang ingetrokken en de gekoppelde werkplek gestopt. Een actieve desktopsessie wordt verbroken zodra de werkplek stopt. De opgeslagen gegevens blijven beschikbaar voor beheer.</p>
    <form method="post">
        <input type="hidden" name="token" value="<?= tekst($_SESSION['offboarding_token']) ?>">
        <label><input type="checkbox" name="bevestiging" value="uitdienst" required> Ik bevestig de uitdiensttreding van deze medewerker.</label>
        <button type="submit">Uitdiensttreding aanvragen</button>
    </form>
<?php else: ?>
    <p>Uitdiensttreding is beschikbaar zodra de werkplek en het medewerkersaccount zijn gekoppeld.</p>
<?php endif; ?>
</body></html>
