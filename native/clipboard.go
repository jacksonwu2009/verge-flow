// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"strings"
)

// Recover one particular Markdown serialization seen when copying Clash YAML
// out of a chat. This runs only after ordinary YAML decoding failed. It is
// deliberately not a general HTML decoder and never rewrites valid YAML.
func copiedClash(body []byte) ([]byte, bool) {
	if !bytes.Contains(body, []byte("\n&#x20;")) ||
		!bytes.Contains(body, []byte(`\- `)) ||
		(!bytes.Contains(body, []byte("proxies:")) && !bytes.Contains(body, []byte("proxy-providers:")) && !bytes.Contains(body, []byte("rules:"))) {
		return nil, false
	}
	if bytes.Count(body, []byte("\\\n"))+bytes.Count(body, []byte("\\\r\n")) < 3 {
		return nil, false
	}
	var out strings.Builder
	out.Grow(len(body))
	for line := range strings.Lines(string(body)) {
		line = strings.TrimSuffix(line, "\n")
		line = strings.TrimSuffix(line, "\r")
		if !strings.HasSuffix(line, `\\`) {
			line = strings.TrimSuffix(line, `\`)
		}
		for {
			if strings.HasPrefix(line, "&#x20;") {
				out.WriteByte(' ')
				line = line[6:]
				continue
			}
			if strings.HasPrefix(line, " ") {
				out.WriteByte(' ')
				line = line[1:]
				continue
			}
			break
		}
		if strings.HasPrefix(line, `\- `) {
			line = line[1:]
		}
		text := strings.TrimPrefix(line, "- ")
		if strings.HasPrefix(text, "server:") || strings.HasPrefix(text, "servername:") ||
			strings.HasPrefix(text, "url:") || strings.HasPrefix(text, "sni:") ||
			strings.HasPrefix(text, `http\://`) || strings.HasPrefix(text, `https\://`) {
			line = strings.ReplaceAll(line, `\://`, "://")
			line = strings.ReplaceAll(line, `\.`, ".")
		}
		if strings.HasPrefix(text, `'\*.`) || strings.HasPrefix(text, `"\*.`) {
			line = strings.Replace(line, `\*`, "*", 1)
		}
		out.WriteString(line)
		out.WriteByte('\n')
	}
	return []byte(out.String()), true
}
