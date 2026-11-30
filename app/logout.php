<?php
require_once __DIR__ . '/auth.php';
startSessie();
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    header('Allow: POST');
    http_response_code(405);
    exit;
}
if (!isset($_SESSION['uitlogtoken']) || !is_string($_POST['token'] ?? null) ||
    !hash_equals($_SESSION['uitlogtoken'], $_POST['token'])) {
    http_response_code(403);
    exit('Ververs de pagina en probeer opnieuw.');
}
$_SESSION = [];
$cookie = session_get_cookie_params();
setcookie(session_name(), '', time() - 3600, $cookie['path'], $cookie['domain'], $cookie['secure'], true);
session_destroy();
$query = http_build_query(['client_id' => getenv('COGNITO_CLIENT'), 'logout_uri' => BASIS]);
header('Location: https://' . getenv('COGNITO_HOST') . '/logout?' . $query, true, 303);
exit;
