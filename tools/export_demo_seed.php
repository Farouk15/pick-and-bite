<?php
// Exports the Pick & Bite database as the demo's sample data (assets/demo/seed.json). Read-only.
//   C:\xampp\php\php.exe tools\export_demo_seed.php assets\demo\seed.json
// It reads with the server's own PDO settings, so numbers and dates have the same types as in the API.
// Password hashes are not exported: an account gets demo_password only when its password is "password123".
require 'C:/xampp/htdocs/msa-pickup/config/config.php';
require 'C:/xampp/htdocs/msa-pickup/app/Core/Database.php';

if (!isset($argv[1])) {
    fwrite(STDERR, "Usage: php tools/export_demo_seed.php assets/demo/seed.json\n");
    exit(1);
}
$db = Database::getInstance()->getConnection();
$tables = ['Truck', 'Product', 'User', 'TruckAdmin', 'SuperAdmin', 'Cart', 'Checkout', 'Order', 'Review', 'ProductReview',
    'LoyaltyCard', 'Promo', 'Favorite', 'WalletTransaction', 'OrderIssue', 'GroupOrder', 'GroupMember', 'GroupItem'];
$out = ['exported_at' => $db->query('SELECT NOW()')->fetchColumn(), 'tables' => []];
foreach ($tables as $table) {
    $rows = $db->query("SELECT * FROM `$table`")->fetchAll(PDO::FETCH_ASSOC);
    foreach ($rows as &$row) {
        if (array_key_exists('password_hash', $row)) {
            $row['demo_password'] = password_verify('password123', $row['password_hash']) ? 'password123' : null;
            unset($row['password_hash']);
        }
    }
    unset($row);
    $out['tables'][$table] = $rows;
}
file_put_contents($argv[1], json_encode($out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
foreach ($out['tables'] as $name => $rows) {
    echo $name, ': ', count($rows), "\n";
}
