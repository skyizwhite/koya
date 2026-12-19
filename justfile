tw_version := "4.3.0"
tw_bin     := "./bin/tailwindcss"
style_src  := "./assets/style/global.css"
style_dist := "./assets/style/dist.css"
tw_platform := "linux-x64"
tw_sha256  := "73f0e5459054e5cfaa8ab6f3b940f3fbe0f13cc7fd83bc24e7c655033c203400"

[private]
default:
    @just --list

# Download the Tailwind CSS binary and install Lisp dependencies
install:
    mkdir -p ./bin
    curl -fsSLo {{ tw_bin }} https://github.com/tailwindlabs/tailwindcss/releases/download/v{{ tw_version }}/tailwindcss-{{ tw_platform }}
    echo "{{ tw_sha256 }}  {{ tw_bin }}" | sha256sum -c -
    chmod +x {{ tw_bin }}
    qlot install
    git config core.hooksPath .githooks

# Rebuild CSS on every change
watch:
    @{{ tw_bin }} -i {{ style_src }} -o {{ style_dist }} --watch=always

# Build the CSS once
build:
    @{{ tw_bin }} -i {{ style_src }} -o {{ style_dist }} --minify

# Lint the source and the spec
# lint:
#     @mallet src spec

# Run the spec without the slow tests, or every test with `just spec all`
spec scope="":
    @{{ if scope =~ '^(all)?$' { "" } else { error("spec takes nothing or all") } }}sbcl --dynamic-space-size 2048 --noinform --non-interactive --load .qlot/setup.lisp --eval '(handler-bind ((warning (function muffle-warning))) (ql:quickload :koya-spec :silent t))' --eval '(uiop:quit (if (rove:run :koya-spec :style :dot{{ if scope == "all" { "" } else { " :marks (quote (not :slow))" } }}) 0 1))'

# Build the CSS and start the server in development mode (Hunchentoot, localhost:3100)
dev: build
    @qlot exec sbcl --eval '(ql:quickload :koya-server :silent t)' --eval '(koya-server:start)' --eval '(handler-case (loop (sleep 3600)) (sb-sys:interactive-interrupt () (koya-server:stop) (uiop:quit 0)))'

# Open a REPL with the server system loaded
repl:
    @qlot exec sbcl --eval '(ql:quickload :koya-server :silent t)'

# Remove downloaded binaries and Lisp dependencies
clean:
    rm -rf ./bin ./.qlot
