<?php
require_once __DIR__ . '/auth.php';
require_once '/opt/oidc/vendor/autoload.php';
use Firebase\JWT\JWK;
use Firebase\JWT\JWT;

startSessie();
$login = $_SESSION;
$_SESSION = [];
try {
    if (!isset($login['state'], $login['nonce'], $login['verifier']) ||
        !is_string($_GET['state'] ?? null) || !hash_equals($login['state'], $_GET['state']) ||
        !is_string($_GET['code'] ?? null)) {
        throw new RuntimeException('Ongeldige callback');
    }
    $opties = ['http' => ['method' => 'POST', 'timeout' => 10, 'follow_location' => 0,
        'header' => "Content-Type: application/x-www-form-urlencoded\r\n",
        'content' => http_build_query(['grant_type' => 'authorization_code', 'code' => $_GET['code'],
            'client_id' => getenv('COGNITO_CLIENT'), 'redirect_uri' => CALLBACK,
            'code_verifier' => $login['verifier']])]];
    $tokens = json_decode((string) @file_get_contents('https://' . getenv('COGNITO_HOST') . '/oauth2/token',
        false, stream_context_create($opties)), true, 32, JSON_THROW_ON_ERROR);
    $issuer = 'https://cognito-idp.eu-central-1.amazonaws.com/' . getenv('COGNITO_POOL');
    $keys = json_decode((string) @file_get_contents($issuer . '/.well-known/jwks.json', false,
        stream_context_create(['http' => ['timeout' => 10, 'follow_location' => 0]])), true, 32, JSON_THROW_ON_ERROR);
    $claims = JWT::decode($tokens['id_token'], JWK::parseKeySet($keys));
    if (($claims->iss ?? '') !== $issuer || ($claims->aud ?? '') !== getenv('COGNITO_CLIENT') ||
        ($claims->token_use ?? '') !== 'id' || ($claims->nonce ?? '') !== $login['nonce'] ||
        empty($claims->sub) || ($claims->exp ?? 0) <= time()) {
        throw new RuntimeException('Ongeldig ID-token');
    }
    session_regenerate_id(true);
    $_SESSION['gebruiker'] = $claims->{'cognito:username'} ?? $claims->sub;
    $_SESSION['uitlogtoken'] = willekeurig();
    $_SESSION['vervalt'] = min($claims->exp, time() + 3600);
    $_SESSION['hr'] = in_array('HR', $claims->{'cognito:groups'} ?? [], true);
    header('Location: ' . BASIS . ($login['overzicht'] ? '?pagina=aanvragen' : ''), true, 303);
} catch (Throwable $e) {
    http_response_code(401);
    exit('Inloggen mislukt. Open het portaal opnieuw om het nogmaals te proberen.');
}
