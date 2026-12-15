<?php
// Copyright 2026 Carnegie Mellon University. All Rights Reserved.
// Released under a MIT (SEI)-style license. See LICENSE.md in the project root for license information.

// Loaded by config.php before lib/setup.php when moodle.lockConfig is true.
// Defines every moodle.config setting in config.php, so Moodle uses it on every request whatever
// the database holds, and its admin pages show it read-only ("Defined in config.php").
// lib/setup.php snapshots $CFG into $CFG->config_php_settings and keeps
// $CFG->forced_plugin_settings, which is why this must run before it.
//
// The inputs are environment variables, which kubelet does not refresh under a running container
// the way it does mounted ConfigMaps and Secrets:
//   MOODLE_LOCKCONFIG_VALUES  moodle.config's plain values, by component (the settings Secret)
//   MOODLE_LOCKCONFIG_SHA256  their hash, literal in the pod spec
//   MOODLE_LOCKCONFIG_REFS    its Secret references, literal in the pod spec: which
//                             MOODLE_CFGSECRET_n holds which setting
// A container that restarts reads the settings Secret again, and a later release may have changed
// it, so values that no longer match the pod's hash are refused rather than paired with the pod's
// references; the rollout replaces the pod.
// Anything missing or malformed fails the request instead of serving with the lock off.
// config.php loads this when MOODLE_LOCKCONFIG_VALUES is set, or when the boot's check left
// /tmp/.moodle-lockconfig in this container, so a process that lost the environment fails too.
//
// Defining MOODLE_LOCKCONFIG_PREFLIGHT before loading config.php makes this report and exit, which
// is how the boot checks that config.php loads it, and before lib/setup.php.
(function () {
    global $CFG;
    if (defined('MOODLE_LOCKCONFIG_LOADED')) {
        return; // a second require of the same file
    }
    if (isset($CFG->config_php_settings)) {
        throw new \RuntimeException('lockConfig: loaded after lib/setup.php; config.php must load it before');
    }
    $env = function (string $name) {
        $data = json_decode((string) getenv($name), true);
        if (!is_array($data)) {
            throw new \RuntimeException("lockConfig: $name is not set or not JSON");
        }
        return $data;
    };
    $plain = $env('MOODLE_LOCKCONFIG_VALUES');
    $sha = getenv('MOODLE_LOCKCONFIG_SHA256');
    if ($sha === false) {
        throw new \RuntimeException('lockConfig: MOODLE_LOCKCONFIG_SHA256 is not set');
    }
    if (!hash_equals($sha, hash('sha256', (string) getenv('MOODLE_LOCKCONFIG_VALUES')))) {
        throw new \RuntimeException('lockConfig: MOODLE_LOCKCONFIG_VALUES does not match this pod\'s MOODLE_LOCKCONFIG_SHA256: '
            . 'the settings Secret changed after the pod was created, and the rollout replaces the pod');
    }
    $settings = [];
    // An object of component objects; json_decode makes both arrays with string keys.
    foreach ($plain as $component => $values) {
        if (!is_string($component) || !is_array($values)) {
            throw new \RuntimeException('lockConfig: MOODLE_LOCKCONFIG_VALUES is not an object of components');
        }
        foreach ($values as $name => $value) {
            if (!is_string($name)) {
                throw new \RuntimeException("lockConfig: MOODLE_LOCKCONFIG_VALUES.$component is not an object of settings");
            }
            $settings[] = [$component, $name, $value];
        }
    }
    foreach ($env('MOODLE_LOCKCONFIG_REFS') as $ref) {
        foreach (['env', 'plugin', 'name'] as $field) {
            if (!is_array($ref) || !isset($ref[$field]) || !is_string($ref[$field]) || $ref[$field] === '') {
                throw new \RuntimeException('lockConfig: MOODLE_LOCKCONFIG_REFS is not a list of references');
            }
        }
        $value = getenv($ref['env']);
        if ($value === false) {
            throw new \RuntimeException("lockConfig: {$ref['env']} is not set");
        }
        $settings[] = [$ref['plugin'], $ref['name'], $value];
    }
    foreach ($settings as [$component, $name, $value]) {
        if (is_bool($value)) {
            $value = $value ? '1' : '0'; // as setup_environment.php set_configs() stores it
        }
        if (!is_scalar($value)) {
            throw new \RuntimeException("lockConfig: $component/$name is not a scalar");
        }
        // config.php's own definition wins without the lock, so the lock must not replace it:
        // the chart's safeguards such as disableupdateautodeploy are set there.
        $defined = ($component === 'core') ? property_exists($CFG, $name)
            : isset($CFG->forced_plugin_settings[$component][$name]);
        if ($defined) {
            throw new \RuntimeException("lockConfig: $component/$name is already defined in config.php; remove it from moodle.config");
        }
        if ($component === 'core') {
            $CFG->$name = (string) $value; // settings from the database are always strings
        } else {
            $CFG->forced_plugin_settings[$component][$name] = (string) $value;
        }
    }
    define('MOODLE_LOCKCONFIG_LOADED', count($settings));
    if (defined('MOODLE_LOCKCONFIG_PREFLIGHT')) {
        echo 'lockConfig: ' . count($settings) . " moodle.config settings defined in config.php\n";
        exit(0);
    }
})();
