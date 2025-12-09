#!/bin/bash
# Installation script for Python 3.12 dependencies
# This script installs/upgrades OpenCV and ensures cv2 is available for Camelot

set -e

echo "Installing Python 3.12 dependencies for Camelot..."

# Set up pyenv if available
if [ -d "$HOME/.pyenv" ]; then
    export PYENV_ROOT="$HOME/.pyenv"
    export PATH="$PYENV_ROOT/bin:$PATH"
    eval "$(pyenv init - bash)" 2>/dev/null || true
fi

# Check if Python 3.12 is available
if command -v python3.12 &> /dev/null; then
    PYTHON_CMD="python3.12"
    PIP_CMD="python3.12 -m pip"
elif command -v python3 &> /dev/null && python3 --version | grep -q "3.12"; then
    PYTHON_CMD="python3"
    PIP_CMD="python3 -m pip"
else
    echo "Error: Python 3.12 not found. Please install Python 3.12 first."
    echo ""
    echo "For Ubuntu 20.04, use pyenv (recommended):"
    echo "  ./install_python312.sh"
    echo ""
    echo "Or manually:"
    echo "  curl https://pyenv.run | bash"
    echo "  export PYENV_ROOT=\"\$HOME/.pyenv\""
    echo "  export PATH=\"\$PYENV_ROOT/bin:\$PATH\""
    echo "  eval \"\$(pyenv init - bash)\""
    echo "  pyenv install 3.12.8"
    echo "  pyenv local 3.12.8"
    exit 1
fi

echo "Using Python: $($PYTHON_CMD --version)"

# Upgrade pip
echo "Upgrading pip..."
$PIP_CMD install --upgrade pip

# Install/upgrade OpenCV (using opencv-python instead of opencv-python-headless for cv2 compatibility)
echo "Installing/upgrading OpenCV..."
$PIP_CMD install --upgrade "opencv-python>=4.10.0"

# Install all requirements
echo "Installing all requirements..."
$PIP_CMD install -r requirements.txt

# Verify cv2 is available
echo "Verifying cv2 installation..."
$PYTHON_CMD -c "import cv2; print(f'OpenCV version: {cv2.__version__}')" || {
    echo "Error: cv2 module not available. Trying to fix..."
    $PIP_CMD uninstall -y opencv-python-headless 2>/dev/null || true
    $PIP_CMD install --upgrade opencv-python
    $PYTHON_CMD -c "import cv2; print(f'OpenCV version: {cv2.__version__}')" || {
        echo "Error: cv2 still not available. Please check your installation."
        exit 1
    }
}

# Verify Camelot can import cv2
echo "Verifying Camelot can access cv2..."
$PYTHON_CMD -c "import camelot; import cv2; print('Camelot and cv2 are both available!')" || {
    echo "Warning: Camelot may not be able to access cv2. This might cause issues."
}

echo ""
echo "Installation complete!"
echo "OpenCV version: $($PYTHON_CMD -c 'import cv2; print(cv2.__version__)')"
echo "Camelot version: $($PYTHON_CMD -c 'import camelot; print(camelot.__version__)')"

