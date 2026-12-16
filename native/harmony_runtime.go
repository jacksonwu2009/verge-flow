//go:build openharmony && ohos

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"os"
	"os/openharmony"
	"path/filepath"
	"sync"
)

func init() {
	var once sync.Once
	var problem error
	prepareHarmony = func(dir string) error {
		// Derive all paths from the application's private Context.filesDir.
		// Never assume that a Unix /tmp or a user's HOME is writable.
		once.Do(func() {
			cache := filepath.Join(dir, "core-cache")
			temp := filepath.Join(cache, "tmp")
			if problem = os.MkdirAll(temp, 0700); problem == nil {
				problem = openharmony.Configure(openharmony.Config{FilesDir: dir, CacheDir: cache, TempDir: temp})
			}
		})
		return problem
	}
}
