tw_version := "4.3.0"
tw_bin     := "./bin/tailwindcss"
style_src  := "./assets/style/global.css"
style_dist := "./assets/style/dist.css"
tw_platform := "linux-x64"
tw_sha256  := "73f0e5459054e5cfaa8ab6f3b940f3fbe0f13cc7fd83bc24e7c655033c203400"
mocha_version := "12.0.3"
mocha_sha256  := "7ac4696c5a84aa2c0daa5d01d6be813d5ac94da0c4722e0545bad26606a2b638"
mocha_css_sha256 := "901ff95fdb6bc954c85fd7ad79095d1a1321faf63f2ef282f172868c0605aa8e"
chai_version := "6.3.0"
chai_sha256  := "89e5418f06b7871fadf9230618d78a7eb352c62840fd576b51db3509ccb96a1f"

[private]
default:
    @just --list

# Download the Tailwind CSS binary and what spec-js needs, and install Lisp dependencies
install: install-spec-js
    mkdir -p ./bin
    curl -fsSLo {{ tw_bin }} https://github.com/tailwindlabs/tailwindcss/releases/download/v{{ tw_version }}/tailwindcss-{{ tw_platform }}
    echo "{{ tw_sha256 }}  {{ tw_bin }}" | sha256sum -c -
    chmod +x {{ tw_bin }}
    qlot install
    git config core.hooksPath .githooks
    qlot exec sbcl --noinform --non-interactive --eval '(ql:quickload (list :cl-mcp :cl-mcp/worker) :silent t)'

# Download Mocha and Chai, which spec-js runs on
install-spec-js:
    mkdir -p ./bin
    curl -fsSLo ./bin/mocha.js https://cdn.jsdelivr.net/npm/mocha@{{ mocha_version }}/mocha.js
    curl -fsSLo ./bin/mocha.css https://cdn.jsdelivr.net/npm/mocha@{{ mocha_version }}/mocha.css
    curl -fsSLo ./bin/chai.js https://cdn.jsdelivr.net/npm/chai@{{ chai_version }}/index.js
    echo "{{ mocha_sha256 }}  ./bin/mocha.js" | sha256sum -c -
    echo "{{ mocha_css_sha256 }}  ./bin/mocha.css" | sha256sum -c -
    echo "{{ chai_sha256 }}  ./bin/chai.js" | sha256sum -c -

# Rebuild CSS on every change
watch:
    @{{ tw_bin }} -i {{ style_src }} -o {{ style_dist }} --watch=always

# Build the CSS once
build:
    @{{ tw_bin }} -i {{ style_src }} -o {{ style_dist }} --minify

# Lint the source and the spec
# lint:
#     @mallet src spec

# Run the spec without the slow tests, only those with `just spec slow`, or every test with `just spec all`
spec scope="":
    @{{ if scope =~ '^(slow|all)?$' { "" } else { error("spec takes nothing, slow or all") } }}sbcl --dynamic-space-size 2048 --noinform --non-interactive --load .qlot/setup.lisp --eval '(handler-bind ((warning (function muffle-warning))) (ql:quickload :koya-spec :silent t))' --eval '(uiop:quit (if (rove:run :koya-spec :style :dot{{ if scope == "all" { "" } else if scope == "slow" { " :marks :slow" } else { " :marks (quote (not :slow))" } }}) 0 1))'

# Run the spec of koya.js; set up agent-browser beforehand
spec-js:
    #!/bin/sh
    export AGENT_BROWSER_SESSION="koya-spec-js-$$"
    trap 'agent-browser close >/dev/null' EXIT
    agent-browser --allow-file-access open "file://$PWD/spec/js/index.html" >/dev/null && agent-browser eval results

# Build the CSS and start the server in development mode (Hunchentoot, localhost:3100)
dev: build
    @qlot exec sbcl --eval '(ql:quickload :koya-dev :silent t)' --eval '(org.shirakumo.verbose:output-here)' --eval '(koya-dev:start)' --eval '(handler-case (loop (sleep 3600)) (sb-sys:interactive-interrupt () (koya-dev:stop) (org.shirakumo.verbose:flush) (uiop:quit 0)))'

# Open a REPL with the server and the development server loaded
repl:
    @qlot exec sbcl --eval '(ql:quickload :koya-dev :silent t)' --eval '(org.shirakumo.verbose:output-here)'

# Remove downloaded binaries and Lisp dependencies
clean:
    rm -rf ./bin ./.qlot
