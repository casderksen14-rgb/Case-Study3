<?php
const CALLBACK = 'http://localhost:8090/callback.php';
const BASIS = 'http://localhost:8090/';

function startSessie(): void
{
    session_start(['use_strict_mode' => 1, 'cookie_httponly' => 1, 'cookie_samesite' => 'Lax']);
    header('Cache-Control: no-store');
}

function willekeurig(): string
{
    return bin2hex(random_bytes(32));
}

function vereisHr(): void
{
    startSessie();
    if (($_SESSION['vervalt'] ?? 0) > time()) {
        if (($_SESSION['hr'] ?? false) === true) {
            return;
        }
        http_response_code(403);
        exit('Toegang geweigerd. Voor dit portaal is de HR-rol vereist.');
    }
    if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
        http_response_code(401);
        exit('Log opnieuw in om een aanvraag in te dienen.');
    }
    if (($_SERVER['HTTP_HOST'] ?? '') !== 'localhost:8090') {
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
