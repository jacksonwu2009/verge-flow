// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/ulikunitz/xz/lzma"
)

// Only the app's packaged rule databases use this path. Never interpret a
// profile, provider URL or remote file as a compressed local asset.
var builtinRules = map[string]struct {
	size int64
	hash string
}{
	"geoip.metadb": {8518834, "90cf2cee77ab8202d4315491f9f85d7f8c6a1861907bf21ba9799d27df6010ba"},
	"GeoSite.dat":  {4375397, "abd006f37ee36c8fb3c3ea0b6ca1c5770a641798c1e38775cf5886942ed43d7f"},
}

func installRules(dir, name string, packed []byte) error {
	invalid := errors.New("规则库不完整")
	def, ok := builtinRules[name]
	if !ok || dir == "" || len(packed) > 3<<20 {
		return invalid
	}
	source, err := (lzma.ReaderConfig{DictCap: 1 << 20}).NewReader(bytes.NewReader(packed))
	if err != nil {
		return invalid
	}
	out, err := os.CreateTemp(dir, ".rules-*")
	if err != nil {
		return invalid
	}
	defer os.Remove(out.Name())
	hash := sha256.New()
	n, writeErr := io.Copy(io.MultiWriter(out, hash), io.LimitReader(source, def.size+1))
	closeErr := out.Close()
	if writeErr != nil || closeErr != nil || n != def.size || fmt.Sprintf("%x", hash.Sum(nil)) != def.hash {
		return invalid
	}
	if err = os.Rename(out.Name(), filepath.Join(dir, name)); err != nil {
		return invalid
	}
	return nil
}
