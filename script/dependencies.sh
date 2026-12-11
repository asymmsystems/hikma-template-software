#!/bin/bash
# Install project dependencies

echo "Installing dependencies..."

# Detect OS
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    brew install emacs git plantuml pandoc inotify-tools graphviz
elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
    # Linux
    if command -v apt-get >/dev/null; then
        sudo apt-get update
        sudo apt-get install -y emacs git plantuml pandoc inotify-tools graphviz
    elif command -v yum >/dev/null; then
        sudo yum install -y emacs git plantuml pandoc inotify-tools graphviz
    fi
fi

echo "✓ Dependencies installed"

