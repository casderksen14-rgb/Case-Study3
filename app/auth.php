<?php
const CALLBACK = 'https://portaal.hr.internal/callback.php';
const BASIS = 'https://portaal.hr.internal/';

function startSessie(): void
{
    session_start(['use_strict_mode' => 1, 'cookie_httponly' => 1, 'cookie_samesite' => 'Lax']);
    header('Cache-Control: no-store');
}

function willekeurig(): string
{
    return bin2hex(random_bytes(32));
}

function accountMenu(): void
{
    ?>
    <form method="post" action="./logout.php" style="display:flex;align-items:center;gap:12px;flex-wrap:wrap;margin:0">
        <span>Ingelogd als <strong><?= htmlspecialchars($_SESSION['gebruiker'], ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8') ?></strong></span>
        <input type="hidden" name="token" value="<?= $_SESSION['uitlogtoken'] ?>">
        <button type="submit">Uitloggen</button>
    </form>
    <?php
}

function vereisHr(): void
{
    startSessie();
    if (($_SESSION['vervalt'] ?? 0) > time() && isset($_SESSION['gebruiker'], $_SESSION['uitlogtoken'])) {
        if (($_SESSION['hr'] ?? false) === true) {
            return;
        }
        http_response_code(403);
        echo '<!doctype html><html lang="nl"><meta charset="utf-8"><title>Toegang geweigerd</title><main style="font:16px system-ui;padding:24px"><header style="display:flex;justify-content:flex-end">';
        accountMenu();
        exit('</header><h1>Toegang geweigerd</h1><p>Voor dit portaal is de HR-rol vereist.</p></main></html>');
    }
    if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
        http_response_code(401);
        exit('Log opnieuw in om een aanvraag in te dienen.');
    }
    if (($_SERVER['HTTP_HOST'] ?? '') !== 'portaal.hr.internal') {
        header('Location: ' . BASIS);
        exit;
    }
    $_SESSION = ['state' => willekeurig(), 'nonce' => willekeurig(), 'verifier' => willekeurig(),
        'overzicht' => ($_GET['pagina'] ?? '') === 'aanvragen'];
    $challenge = rtrim(strtr(base64_encode(hash('sha256', $_SESSION['verifier'], true)), '+/', '-_'), '=');
    $query = http_build_query(['response_type' => 'code', 'client_id' => getenv('COGNITO_CLIENT'),
        'redirect_uri' => CALLBACK, 'scope' => 'openid', 'state' => $_SESSION['state'],
        'nonce' => $_SESSION['nonce'], 'code_challenge' => $challenge, 'code_challenge_method' => 'S256']);
    header('Location: https://' . getenv('COGNITO_HOST') . '/oauth2/authorize?' . $query);
    exit;
}
