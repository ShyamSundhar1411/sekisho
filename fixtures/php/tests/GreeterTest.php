<?php

declare(strict_types=1);

require __DIR__ . '/../vendor/autoload.php';

use Fixture\Greeter;

if (Greeter::greet('sekisho') !== 'hello, sekisho') {
    fwrite(STDERR, "greet() returned the wrong text\n");
    exit(1);
}
echo "ok\n";
