// SPDX-License-Identifier: GPL-3.0-only
// A small, private, UTF-8 request ABI. No HTTP controller, listening proxy or shell.
package main

/*
#cgo android LDFLAGS: -L${SRCDIR}/../build/cgo/android-arm64 -lflow_bridge -ldl -lm -llog
#cgo darwin,!ios LDFLAGS: -L${SRCDIR}/../build/cgo/macos -lflow_bridge -framework Security -framework CoreFoundation
#include <stdlib.h>
char* vf_decode(const char*,const char*,const char*,const char*,const char*);
void vf_free(char*);
*/
import "C"
import (
	"encoding/json"
	"errors"
	"github.com/metacubex/mihomo/log"
	logrus "github.com/sirupsen/logrus"
	"io"
	"math"
	"runtime"
	"runtime/debug"
	"strconv"
	"strings"
	"unsafe"
)

const maxSize = 8 << 20

type obj = map[string]any
type request struct {
	Op, Home, URL, Disposition, Interval, Usage string
	Mode, Group, Node, TestURL, ID, DNS, Extra  string
	IPv6                                        bool
	Selected                                    map[string]string
}

func init() {
	log.SetLevel(log.SILENT)
	logrus.SetOutput(io.Discard)
	if runtime.GOOS == "ios" {
		debug.SetMemoryLimit(28 << 20)
		debug.SetGCPercent(30)
		runtime.GOMAXPROCS(2)
	}
}
func metadata(r request, body []byte) (obj, error) {
	if r.URL == "" {
		r.URL = "https://local.invalid/import.yaml"
	}
	parts := []string{r.URL, r.Disposition, r.Interval, r.Usage}
	if body != nil {
		parts = append(parts, string(body))
	}
	var args [5]*C.char
	for i, s := range parts {
		if strings.ContainsRune(s, '\x00') {
			return nil, errors.New("内容包含无效字符")
		}
		args[i] = C.CString(s)
		defer C.free(unsafe.Pointer(args[i]))
	}
	result := C.vf_decode(args[0], args[1], args[2], args[3], args[4])
	if result == nil {
		return nil, errors.New("无法识别订阅内容或链接，请检查格式")
	}
	defer C.vf_free(result)
	f := strings.Split(C.GoString(result), "\n")
	o := obj{"name": f[0]}
	if body == nil {
		o["url"] = f[1]
		return o, nil
	}
	for i, key := range []string{"interval", "upload", "download", "total", "expire"} {
		if i+1 < len(f) {
			n, _ := strconv.ParseUint(f[i+1], 10, 64)
			o[key] = min(n, math.MaxInt64)
		}
	}
	return o, nil
}

func callWithFD(data, body []byte, fd int) (result []byte) {
	defer func() {
		if recover() != nil {
			result = []byte(`{"error":"内核未能处理此配置，请检查节点和规则"}`)
		}
	}()
	var r request
	if len(data) > (2<<20) || len(body) > maxSize || json.Unmarshal(data, &r) != nil {
		return []byte(`{"error":"请求无效或配置超过 8 MB"}`)
	}
	reply, err := handle(r, body, fd)
	if err != nil {
		reply = obj{"error": err.Error()}
	}
	if reply == nil {
		reply = obj{}
	}
	b, err := json.Marshal(reply)
	if err != nil {
		return []byte(`{"error":"无法读取内核状态"}`)
	}
	return b
}

//export VFCall
func VFCall(req *C.char, size C.int, raw *C.char, n C.int, fd C.int) *C.char {
	if size <= 0 || size > 2<<20 || n < 0 || n > maxSize || req == nil || (n > 0 && raw == nil) {
		return C.CString(`{"error":"请求或配置大小无效"}`)
	}
	var body []byte
	if n > 0 {
		body = C.GoBytes(unsafe.Pointer(raw), n)
	}
	data := C.GoBytes(unsafe.Pointer(req), size)
	return C.CString(string(callWithFD(data, body, int(fd))))
}

func main() {}
