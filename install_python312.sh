#!/bin/bash
# Install Python 3.12 using pyenv (for Ubuntu 20.04 where deadsnakes PPA doesn't provide Python 3.12)

set -e

echo "Installing Python 3.12 using pyenv..."

# Check if pyenv is installed
if [ ! -d "$HOME/.pyenv" ]; then
    echo "Installing pyenv..."
    curl https://pyenv.run | bash
fi

# Set up pyenv in current shell
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init - bash)"

# Check if Python 3.12 is already installed
if pyenv versions | grep -q "3.12"; then
    echo "Python 3.12 is already installed via pyenv"
    PYTHON_VERSION=$(pyenv versions | grep "3.12" | head -1 | awk '{print $1}' | tr -d '*')
    echo "Found: $PYTHON_VERSION"
else
    echo "Installing Python 3.12.8 (this may take several minutes)..."
    echo "Note: This requires build dependencies. If installation fails, run:"
    echo "  sudo apt-get install -y make build-essential libssl-dev zlib1g-dev libbz2-dev libreadline-dev libsqlite3-dev wget curl llvm libncurses5-dev libncursesw5-dev xz-utils tk-dev libffi-dev liblzma-dev python3-openssl git"
    echo ""
    
    pyenv install 3.12.8
    pyenv global 3.12.8
    PYTHON_VERSION="3.12.8"
fi

# Set Python 3.12 as the version for this project
cd "$(dirname "$0")"
pyenv local $PYTHON_VERSION

echo ""
echo "Python 3.12 installation complete!"
echo "Version: $(python3.12 --version 2>/dev/null || python3 --version)"
echo ""
echo "To use Python 3.12 in new shells, add to your ~/.bashrc:"
echo "  export PYENV_ROOT=\"\$HOME/.pyenv\""
echo "  export PATH=\"\$PYENV_ROOT/bin:\$PATH\""
echo "  eval \"\$(pyenv init - bash)\""
echo ""
echo "Now run: ./install_python_deps.sh"





