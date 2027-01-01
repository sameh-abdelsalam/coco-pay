<?php
// Receives CoCo Pay messages. Put the store's webhook_secret in the COCOPAY_SECRET environment variable.
$body = file_get_contents('php://input');
$ok = preg_match('/^t=(\d+),v1=([0-9a-f]{64})$/', $_SERVER['HTTP_COCOPAY_SIGNATURE'] ?? '', $m)
    && abs(time() - (int) $m[1]) <= 300
    && getenv('COCOPAY_SECRET')
    && hash_equals(hash_hmac('sha256', $m[1] . '.' . $body, getenv('COCOPAY_SECRET')), $m[2]);
if (!$ok) {
    http_response_code(401);
    exit;
}

$event = json_decode($body, true);
if ($event['type'] === 'payment.paid') {
    $payment = $event['data'];
    // Mark the order $payment['reference'] as paid, once: the same message may come twice.
    // Compare $payment['amount'] (piasters) with the order's total first.
    error_log('paid: ' . $payment['reference']);
}
http_response_code(200);
