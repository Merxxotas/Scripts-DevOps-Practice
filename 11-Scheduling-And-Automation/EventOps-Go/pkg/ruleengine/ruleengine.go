// Package ruleengine parses, validates, and matches EventOps rules.
package ruleengine

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
)

// Rule represents a single EventOps automation rule.
type Rule struct {
	Name      string `json:"name"`
	Type      string `json:"type"`
	Endpoint  string `json:"endpoint,omitempty"`
	WatchPath string `json:"watch_path,omitempty"`
	Action    string `json:"action"`
}

// Config represents the root structure of rules.json.
type Config struct {
	Rules []Rule `json:"rules"`
}

// RuleEngine handles rule storage, validation, and event matching.
type RuleEngine struct {
	rules []Rule
}

// NewRuleEngine initializes an empty RuleEngine.
func NewRuleEngine() *RuleEngine {
	return &RuleEngine{
		rules: make([]Rule, 0),
	}
}

// LoadFromFile reads and validates rules from a JSON file.
func (re *RuleEngine) LoadFromFile(filePath string) ([]Rule, error) {
	data, err := os.ReadFile(filePath)
	if err != nil {
		return nil, fmt.Errorf("failed to read config file %s: %w", filePath, err)
	}

	var cfg Config
	if err := json.Unmarshal(data, &cfg); err != nil {
		return nil, fmt.Errorf("invalid JSON schema in %s: %w", filePath, err)
	}

	return re.LoadFromConfig(&cfg)
}

// LoadFromConfig validates and registers rules from a Config struct.
func (re *RuleEngine) LoadFromConfig(cfg *Config) ([]Rule, error) {
	if cfg == nil || len(cfg.Rules) == 0 {
		return nil, fmt.Errorf("configuration rules list cannot be empty")
	}

	seenNames := make(map[string]bool)
	validated := make([]Rule, 0, len(cfg.Rules))

	for idx, r := range cfg.Rules {
		rule, err := re.validateRule(r, idx)
		if err != nil {
			return nil, err
		}

		if seenNames[rule.Name] {
			return nil, fmt.Errorf("duplicate rule name found: '%s'", rule.Name)
		}
		seenNames[rule.Name] = true
		validated = append(validated, rule)
	}

	re.rules = validated
	return re.rules, nil
}

func (re *RuleEngine) validateRule(r Rule, idx int) (Rule, error) {
	if strings.TrimSpace(r.Name) == "" {
		return r, fmt.Errorf("rule at index %d missing valid 'name'", idx)
	}

	if r.Type != "webhook" && r.Type != "file_change" {
		return r, fmt.Errorf("rule '%s' has invalid type '%s' (must be 'webhook' or 'file_change')", r.Name, r.Type)
	}

	if strings.TrimSpace(r.Action) == "" {
		return r, fmt.Errorf("rule '%s' missing valid 'action' command", r.Name)
	}

	// Reject actions that match known destructive shell patterns.
	// This is a blocklist of examples, not a full sandbox — see the Security
	// Model section in README.md for the complete threat model.
	if err := validateActionSafety(r.Name, r.Action); err != nil {
		return r, err
	}

	if r.Type == "webhook" {
		if strings.TrimSpace(r.Endpoint) == "" {
			return r, fmt.Errorf("rule '%s' of type 'webhook' requires valid 'endpoint'", r.Name)
		}
		if !strings.HasPrefix(r.Endpoint, "/") {
			r.Endpoint = "/" + r.Endpoint
		}
	}

	if r.Type == "file_change" {
		if strings.TrimSpace(r.WatchPath) == "" {
			return r, fmt.Errorf("rule '%s' of type 'file_change' requires valid 'watch_path'", r.Name)
		}
		absPath, err := filepath.Abs(r.WatchPath)
		if err == nil {
			r.WatchPath = absPath
		}
		// Validate after resolution so that "../../etc/passwd" is caught
		// as "/etc/passwd" rather than as a relative path.
		if err := validateWatchPath(r.Name, r.WatchPath); err != nil {
			return r, err
		}
	}

	return r, nil
}

// validateActionSafety rejects action strings that match known destructive
// shell patterns. It is a defence-in-depth blocklist, not a sandbox: a
// determined attacker with write access to rules.json can bypass it. The
// real mitigation is file-permission hardening (see README Security Model).
func validateActionSafety(ruleName, action string) error {
	if p := actionPattern(strings.ToLower(action)); p != "" {
		return fmt.Errorf(
			"rule %q: action contains a blocklisted destructive pattern %q; "+
				"review rules.json and restrict its file permissions (see README Security Model)",
			ruleName, p,
		)
	}
	return nil
}

// actionPattern scans shell words and separators, not the full shell grammar.
func actionPattern(action string) string {
	command, started := true, false
	var word strings.Builder
	var quote byte
	var name, arg, redirect, pipe, found, wrapper string
	optionValue := false
	check := func() {
		if !started {
			return
		}
		w := word.String()
		base := w
		if i := strings.LastIndexByte(base, '/'); i >= 0 {
			base = base[i+1:]
		}
		if redirect != "" {
			if redirect == ">" {
				for _, device := range []string{"/dev/sda", "/dev/nvme"} {
					if strings.HasPrefix(w, device) && found == "" {
						found = "> " + device
					}
				}
			}
			redirect = ""
		} else if command {
			if optionValue {
				optionValue = false
			} else if wrapper != "" && strings.HasPrefix(w, "-") {
				optionValue = (wrapper == "sudo" && (w == "-u" || w == "-g" || w == "-h" || w == "-p" || w == "-c")) ||
					(wrapper == "env" && (w == "-u" || w == "--unset" || w == "-c" || w == "--chdir"))
			} else if strings.Contains(w, "=") {
				// Assignment before the executable does not consume its position.
			} else if base == "sudo" || base == "env" {
				wrapper = base
			} else {
				name, arg, command = base, "", false
				match, _ := regexp.MatchString(`^mkfs(\.[[:alnum:]_-]+)?$`, base)
				if match && found == "" {
					found = "mkfs"
				}
				if pipe != "" && (base == "sh" || base == "bash") && found == "" {
					found = pipe + base
				}
				pipe = ""
			}
		} else {
			if name == "rm" && arg == "-rf" && found == "" {
				if w == "/" {
					found = "rm -rf /"
				} else if strings.HasPrefix(w, "~") {
					found = "rm -rf ~"
				} else if strings.HasPrefix(w, "$home") {
					found = "rm -rf $home"
				}
			}
			if name == "dd" && strings.HasPrefix(w, "if=") && found == "" {
				found = "dd if="
			}
			arg = w
		}
		started = false
		word.Reset()
	}
	for i := 0; i < len(action); i++ {
		c := action[i]
		if c == '\\' && quote != '\'' && i+1 < len(action) {
			if quote == 0 || strings.ContainsRune(`\"$`+"`"+"\n", rune(action[i+1])) {
				i++
				started = true
				word.WriteByte(action[i])
				continue
			}
		}
		if quote != 0 {
			if c == quote {
				quote = 0
			} else {
				word.WriteByte(c)
			}
			continue
		}
		if c == '\'' || c == '"' {
			quote, started = c, true
		} else if strings.ContainsRune(" \t\r\n;|&<>", rune(c)) {
			check()
			if c == '>' || c == '<' {
				redirect = string(c)
			}
			if strings.ContainsRune("\n;|&", rune(c)) {
				command, redirect, pipe, wrapper, optionValue = true, "", "", "", false
				if c == '|' {
					pipe = "|"
					if i+1 < len(action) && action[i+1] == ' ' {
						pipe = "| "
					}
				}
			}
		} else {
			started = true
			word.WriteByte(c)
		}
	}
	check()
	return found
}

// validateWatchPath rejects watch_path values that target protected OS
// directories. The check runs after filepath.Abs resolution so that
// traversal sequences like "../../etc/passwd" are caught.
func validateWatchPath(ruleName, path string) error {
	var blocked []string
	if runtime.GOOS == "windows" {
		blocked = []string{
			`c:\windows`,
			`c:\windows\system32`,
			`c:\program files`,
		}
		lower := strings.ToLower(filepath.Clean(path))
		for _, prefix := range blocked {
			if lower == prefix || strings.HasPrefix(lower, prefix+`\`) {
				return fmt.Errorf(
					"rule %q: watch_path %q targets a protected system directory; "+
						"restrict watch_path to directories the EventOps process user owns",
					ruleName, path,
				)
			}
		}
		return nil
	}
	// Unix
	blocked = []string{
		"/etc", "/sys", "/proc", "/dev", "/boot",
		"/bin", "/sbin", "/usr/bin", "/usr/sbin",
		"/root", "/var/run", "/run",
	}
	clean := filepath.Clean(path)
	for _, prefix := range blocked {
		if clean == prefix || strings.HasPrefix(clean, prefix+"/") {
			return fmt.Errorf(
				"rule %q: watch_path %q targets a protected system directory; "+
					"restrict watch_path to directories the EventOps process user owns",
				ruleName, path,
			)
		}
	}
	return nil
}

// MatchWebhook searches for a rule matching an incoming URI path.
func (re *RuleEngine) MatchWebhook(path string) *Rule {
	normalized := path
	if !strings.HasPrefix(normalized, "/") {
		normalized = "/" + normalized
	}
	if len(normalized) > 1 && strings.HasSuffix(normalized, "/") {
		normalized = strings.TrimSuffix(normalized, "/")
	}

	for _, r := range re.rules {
		if r.Type == "webhook" && r.Endpoint != "" {
			ep := r.Endpoint
			if len(ep) > 1 && strings.HasSuffix(ep, "/") {
				ep = strings.TrimSuffix(ep, "/")
			}
			if ep == normalized {
				ruleCopy := r
				return &ruleCopy
			}
		}
	}
	return nil
}

// MatchFileChange searches for a rule matching a modified file path.
func (re *RuleEngine) MatchFileChange(modifiedPath string) *Rule {
	absMod, err := filepath.Abs(modifiedPath)
	if err != nil {
		absMod = modifiedPath
	}
	absModNorm := filepath.Clean(strings.ToLower(absMod))

	for _, r := range re.rules {
		if r.Type == "file_change" && r.WatchPath != "" {
			rulePathNorm := filepath.Clean(strings.ToLower(r.WatchPath))
			if rulePathNorm == absModNorm {
				ruleCopy := r
				return &ruleCopy
			}
		}
	}
	return nil
}

// GetWebhookRules returns all registered webhook rules.
func (re *RuleEngine) GetWebhookRules() []Rule {
	res := make([]Rule, 0)
	for _, r := range re.rules {
		if r.Type == "webhook" {
			res = append(res, r)
		}
	}
	return res
}

// GetFileChangeRules returns all registered file change rules.
func (re *RuleEngine) GetFileChangeRules() []Rule {
	res := make([]Rule, 0)
	for _, r := range re.rules {
		if r.Type == "file_change" {
			res = append(res, r)
		}
	}
	return res
}
