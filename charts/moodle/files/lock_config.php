<?php
// Copyright 2026 Carnegie Mellon University. All Rights Reserved.
// Released under a MIT (SEI)-style license. See LICENSE.md in the project root for license information.

// Loaded by config.php before lib/setup.php when moodle.lockConfig is true.
// Defines every moodle.config setting in config.php, so Moodle uses it on every request whatever
// the database holds, and its admin pages show it read-only ("Defined in config.php").
// lib/setup.php snapshots $CFG into $CFG->config_php_settings and keeps
// $CFG->forced_plugin_settings, which is why this must run before it.
//
// The two files are the ones the chart already mounts on the Moodle container (deployment.yaml):
//   /opt/sei/config-values/config.json        the config-values volume, plain values
//   /opt/sei/custom-scripts/config-secrets.json the chart-scripts volume, Secret references,
//                                              whose values arrive as MOODLE_CFGSECRET_n env vars
// The chart renders each file exactly when it mounts it, so an absent file means that kind of
// setting is not in moodle.config. A file that is present and unreadable, or a reference whose
// variable is unset, fails the request instead of serving with the lock silently off.
(function () {
    global $CFG;
    $lock = function (string $component, string $name, $value) use (&$CFG) {
        if (is_bool($value)) {
            $value = $value ? '1' : '0'; // as setup_environment.php set_configs() stores it
        }
        if (!is_scalar($value)) {
            throw new \RuntimeException("lockConfig: $component/$name is not a scalar");
        }
        $value = (string) $value; // settings from the database are always strings
        if ($component === 'core') {
            $CFG->$name = $value;
        } else {
            $CFG->forced_plugin_settings[$component][$name] = $value;
        }
    };
    $read = function (string $file) {
        $data = json_decode((string) @file_get_contents($file), true);
        if (!is_array($data)) {
            throw new \RuntimeException("lockConfig: cannot read $file");
        }
        return $data;
    };
    $plain = '/opt/sei/config-values/config.json';
    $refs = '/opt/sei/custom-scripts/config-secrets.json';
    if (is_file($plain)) {
        foreach ($read($plain) as $component => $settings) {
            foreach ($settings as $name => $value) {
                $lock((string) $component, (string) $name, $value);
            }
        }
    }
    if (is_file($refs)) {
        foreach ($read($refs) as $ref) {
            $value = getenv($ref['env']);
            if ($value === false) {
                throw new \RuntimeException("lockConfig: {$ref['env']} is not set");
            }
            $lock($ref['plugin'], $ref['name'], $value);
        }
    }
})();
