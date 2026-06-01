#!/usr/bin/env bash
#
# install_gromacs.sh
# 在 RTX 5090 (Blackwell, sm_120) 服务器上从源码编译安装 GROMACS 2025.3
# 适用环境: AutoDL / Ubuntu 22.04, CUDA >= 12.8
#
# 用法:
#   chmod +x install_gromacs.sh
#   ./install_gromacs.sh
#
# 注意: 编译耗时约十几分钟，建议放在 tmux 里运行，避免 SSH 断开中断。

set -e  # 任何一步出错就立即停止，避免在错误基础上继续

# ============ 可按需修改的变量 ============
GMX_VERSION="2025.3"
INSTALL_PREFIX="/root/autodl-tmp/gromacs"      # 装到数据盘，便于复用
BUILD_DIR="/root/autodl-tmp/gromacs-${GMX_VERSION}"
CUDA_SM="120"                                   # 5090/5070/5080 都是 sm_120
# ==========================================

echo "=============================================="
echo " GROMACS ${GMX_VERSION} 源码编译安装脚本"
echo " 目标架构: sm_${CUDA_SM} (Blackwell)"
echo " 安装路径: ${INSTALL_PREFIX}"
echo "=============================================="

# ---------- 第 0 步: 环境检查 ----------
echo ""
echo ">>> [0/5] 检查 GPU 与 CUDA 环境..."

if ! command -v nvidia-smi &> /dev/null; then
    echo "错误: 找不到 nvidia-smi，请确认 GPU 驱动已安装。"
    exit 1
fi
nvidia-smi --query-gpu=name,driver_version --format=csv,noheader

if ! command -v nvcc &> /dev/null; then
    echo "错误: 找不到 nvcc。请确认 CUDA 工具链已安装且在 PATH 中。"
    echo "      5090 需要 CUDA >= 12.8，否则会报 no kernel image 错误。"
    exit 1
fi

CUDA_VER=$(nvcc --version | grep -oP "release \K[0-9]+\.[0-9]+")
echo "检测到 CUDA 版本: ${CUDA_VER}"

# 简单校验 CUDA 主版本 >= 12 且次版本 >= 8
CUDA_MAJOR=$(echo "$CUDA_VER" | cut -d. -f1)
CUDA_MINOR=$(echo "$CUDA_VER" | cut -d. -f2)
if [ "$CUDA_MAJOR" -lt 12 ] || { [ "$CUDA_MAJOR" -eq 12 ] && [ "$CUDA_MINOR" -lt 8 ]; }; then
    echo "警告: CUDA 版本低于 12.8，sm_120 编译可能失败或运行时报错。"
    echo "      建议更换为 CUDA >= 12.8 的镜像后重试。"
    read -p "仍要继续吗? [y/N] " ans
    [ "$ans" = "y" ] || [ "$ans" = "Y" ] || exit 1
fi

# ---------- 第 1 步: 安装编译依赖 ----------
echo ""
echo ">>> [1/5] 安装编译工具 (build-essential, cmake, wget)..."
apt-get update
apt-get install -y build-essential cmake wget

# ---------- 第 2 步: 升级 CMake (>= 3.28) ----------
echo ""
echo ">>> [2/5] 检查并升级 CMake (GROMACS ${GMX_VERSION} 需要 >= 3.28)..."
CMAKE_VER=$(cmake --version 2>/dev/null | head -1 | grep -oP "[0-9]+\.[0-9]+" | head -1 || echo "0.0")
CMAKE_MAJOR=$(echo "$CMAKE_VER" | cut -d. -f1)
CMAKE_MINOR=$(echo "$CMAKE_VER" | cut -d. -f2)

if [ "$CMAKE_MAJOR" -lt 3 ] || { [ "$CMAKE_MAJOR" -eq 3 ] && [ "$CMAKE_MINOR" -lt 28 ]; }; then
    echo "当前 CMake ${CMAKE_VER} 过低，使用 pip 升级..."
    pip install --upgrade "cmake>=3.28"
    hash -r   # 刷新 shell 命令缓存，让其识别新装的 cmake
fi
echo "CMake 版本: $(cmake --version | head -1)"

# ---------- 第 3 步: 下载并解压源码 ----------
echo ""
echo ">>> [3/5] 下载 GROMACS ${GMX_VERSION} 源码..."
cd "$(dirname "$BUILD_DIR")"

if [ ! -f "gromacs-${GMX_VERSION}.tar.gz" ]; then
    wget "https://ftp.gromacs.org/gromacs/gromacs-${GMX_VERSION}.tar.gz"
fi

if [ ! -d "gromacs-${GMX_VERSION}" ]; then
    tar xfz "gromacs-${GMX_VERSION}.tar.gz"
fi

cd "gromacs-${GMX_VERSION}"
rm -rf build && mkdir build && cd build

# ---------- 第 4 步: 配置并编译 ----------
echo ""
echo ">>> [4/5] CMake 配置 (GPU=CUDA, SM=${CUDA_SM})..."
cmake .. \
    -DGMX_GPU=CUDA \
    -DGMX_CUDA_TARGET_SM="${CUDA_SM}" \
    -DGMX_BUILD_OWN_FFTW=ON \
    -DCMAKE_INSTALL_PREFIX="${INSTALL_PREFIX}" \
    -DCMAKE_BUILD_TYPE=Release

echo ""
echo ">>> 开始编译 (使用 $(nproc) 个核心，请耐心等待)..."
make -j"$(nproc)"
make install

# ---------- 第 5 步: 配置环境变量并验证 ----------
echo ""
echo ">>> [5/5] 配置环境变量并验证..."
source "${INSTALL_PREFIX}/bin/GMXRC"

# 写入 .bashrc，下次登录自动加载 (避免重复写入)
GMXRC_LINE="source ${INSTALL_PREFIX}/bin/GMXRC"
if ! grep -qF "$GMXRC_LINE" ~/.bashrc; then
    echo "$GMXRC_LINE" >> ~/.bashrc
    echo "已将 GMXRC 写入 ~/.bashrc"
fi

echo ""
echo "=============================================="
echo " 安装完成! 版本信息如下:"
echo "=============================================="
gmx --version | grep -E "GROMACS version|GPU support|CUDA"

echo ""
echo "提示: 当前 shell 已可直接用 gmx 命令。"
echo "      新开终端会通过 ~/.bashrc 自动加载，或手动执行:"
echo "      source ${INSTALL_PREFIX}/bin/GMXRC"
