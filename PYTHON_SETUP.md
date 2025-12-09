# Python 3.12 Setup Guide

This guide helps you set up Python 3.12 with OpenCV and Camelot for PDF table extraction.

## Prerequisites

### Installing Python 3.12 on Ubuntu 20.04

**Note:** The deadsnakes PPA does not provide Python 3.12 for Ubuntu 20.04. Use pyenv instead.

#### Option 1: Using pyenv (Recommended)

```bash
cd workout-api

# Run the installation script
./install_python312.sh

# Or install manually:
curl https://pyenv.run | bash

# Add to ~/.bashrc for persistence:
export PYENV_ROOT="$HOME/.pyenv"
export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init - bash)"

# Install Python 3.12
pyenv install 3.12.8
pyenv local 3.12.8
```

#### Option 2: Build from Source (Advanced)

If pyenv doesn't work, you can build Python 3.12 from source:

```bash
# Install build dependencies
sudo apt-get install -y make build-essential libssl-dev zlib1g-dev libbz2-dev \
  libreadline-dev libsqlite3-dev wget curl llvm libncurses5-dev libncursesw5-dev \
  xz-utils tk-dev libffi-dev liblzma-dev python3-openssl git

# Download and build Python 3.12
cd /tmp
wget https://www.python.org/ftp/python/3.12.8/Python-3.12.8.tgz
tar -xzf Python-3.12.8.tgz
cd Python-3.12.8
./configure --enable-optimizations --prefix=/usr/local
make -j$(nproc)
sudo make altinstall
```

## Installation

### Option 1: Using the Installation Script (Recommended)

Run the provided installation script:

```bash
cd workout-api
./install_python_deps.sh
```

This script will:
- Check for Python 3.12
- Upgrade pip
- Install/upgrade OpenCV (opencv-python) to the latest version
- Install all requirements from requirements.txt
- Verify that cv2 is available for Camelot

### Option 2: Manual Installation

If you prefer to install manually:

```bash
cd workout-api

# Using Python 3.12
python3.12 -m pip install --upgrade pip
python3.12 -m pip install -r requirements.txt

# Verify installation
python3.12 -c "import cv2; import camelot; print('OpenCV:', cv2.__version__); print('Camelot:', camelot.__version__)"
```

## Key Changes

The `requirements.txt` has been updated to use `opencv-python` instead of `opencv-python-headless`. This ensures that the `cv2` module is properly available for Camelot, which requires it for table detection.

### Requirements:
- `camelot-py[cv]==0.11.0` - PDF table extraction with cv2 support
- `opencv-python>=4.10.0` - OpenCV with cv2 module (updated from opencv-python-headless)
- `pdfminer.six==20221105` - PDF parsing
- `ghostscript==0.7` - Required for Camelot

## Verification

After installation, verify that everything works:

```bash
python3.12 -c "import cv2; import camelot; print('✓ OpenCV version:', cv2.__version__); print('✓ Camelot version:', camelot.__version__); print('✓ cv2 is available for Camelot!')"
```

## Troubleshooting

### Issue: "ModuleNotFoundError: No module named 'cv2'"

**Solution:** Make sure you're using `opencv-python` (not `opencv-python-headless`):

```bash
python3.12 -m pip uninstall opencv-python-headless
python3.12 -m pip install opencv-python
```

### Issue: Camelot can't find cv2

**Solution:** Ensure both are installed in the same Python environment:

```bash
python3.12 -m pip install --upgrade "camelot-py[cv]" opencv-python
```

### Issue: Python 3.12 not found

**Solution:** Follow the installation steps in the Prerequisites section above.

