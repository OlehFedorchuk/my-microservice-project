#!/usr/bin/env bash
#
# install_dev_tools.sh
# Встановлює Docker, Docker Compose, Python (>= 3.9) та Django.
# Кожен інструмент спершу перевіряється: якщо він уже встановлений,
# крок пропускається.
#
# Підтримувані системи: Ubuntu / Debian (apt), Fedora / RHEL / CentOS (dnf / yum).
# Запуск:  sudo ./install_dev_tools.sh
#

set -euo pipefail

MIN_PY_MAJOR=3
MIN_PY_MINOR=9

# ---------- Допоміжні функції ----------
info()    { echo -e "\e[34m[INFO]\e[0m  $*"; }
ok()      { echo -e "\e[32m[OK]\e[0m    $*"; }
warn()    { echo -e "\e[33m[WARN]\e[0m  $*"; }
error()   { echo -e "\e[31m[ERROR]\e[0m $*" >&2; }

command_exists() { command -v "$1" >/dev/null 2>&1; }

# ---------- Перевірка прав ----------
if [[ $EUID -ne 0 ]]; then
    error "Запустіть скрипт з правами root: sudo $0"
    exit 1
fi

# Користувач, від імені якого запустили sudo (для docker-групи та pip --user)
TARGET_USER="${SUDO_USER:-root}"

# ---------- Визначення пакетного менеджера ----------
if command_exists apt-get; then
    PKG="apt"
elif command_exists dnf; then
    PKG="dnf"
elif command_exists yum; then
    PKG="yum"
else
    error "Не знайдено підтримуваний пакетний менеджер (apt, dnf або yum)."
    exit 1
fi
info "Пакетний менеджер: $PKG"

APT_UPDATED=0
apt_update_once() {
    if [[ $APT_UPDATED -eq 0 ]]; then
        apt-get update -y
        APT_UPDATED=1
    fi
}

pkg_install() {
    case "$PKG" in
        apt)     apt_update_once; DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        dnf|yum) "$PKG" install -y "$@" ;;
    esac
}

# ---------- 1. Docker ----------
install_docker() {
    if command_exists docker; then
        ok "Docker уже встановлено: $(docker --version)"
        return
    fi

    info "Встановлюю Docker..."
    case "$PKG" in
        apt)
            pkg_install ca-certificates curl gnupg
            # shellcheck disable=SC1091
            . /etc/os-release
            install -m 0755 -d /etc/apt/keyrings
            curl -fsSL "https://download.docker.com/linux/${ID}/gpg" \
                | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
            chmod a+r /etc/apt/keyrings/docker.gpg
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/${ID} ${VERSION_CODENAME} stable" \
                > /etc/apt/sources.list.d/docker.list
            APT_UPDATED=0
            pkg_install docker-ce docker-ce-cli containerd.io \
                        docker-buildx-plugin docker-compose-plugin
            ;;
        dnf)
            pkg_install dnf-plugins-core
            # shellcheck disable=SC1091
            . /etc/os-release
            repo_os="centos"; [[ "$ID" == "fedora" ]] && repo_os="fedora"
            dnf config-manager --add-repo "https://download.docker.com/linux/${repo_os}/docker-ce.repo" \
                || dnf config-manager addrepo --from-repofile="https://download.docker.com/linux/${repo_os}/docker-ce.repo"
            pkg_install docker-ce docker-ce-cli containerd.io \
                        docker-buildx-plugin docker-compose-plugin
            ;;
        yum)
            pkg_install yum-utils
            yum-config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
            pkg_install docker-ce docker-ce-cli containerd.io \
                        docker-buildx-plugin docker-compose-plugin
            ;;
    esac

    if command_exists systemctl; then
        systemctl enable --now docker || warn "Не вдалося запустити службу docker через systemctl."
    fi

    if [[ "$TARGET_USER" != "root" ]]; then
        usermod -aG docker "$TARGET_USER"
        info "Користувача '$TARGET_USER' додано до групи docker (перезайдіть у систему, щоб зміни набули чинності)."
    fi

    ok "Docker встановлено: $(docker --version)"
}

# ---------- 2. Docker Compose ----------
install_docker_compose() {
    if docker compose version >/dev/null 2>&1; then
        ok "Docker Compose уже встановлено: $(docker compose version)"
        return
    fi
    if command_exists docker-compose; then
        ok "Docker Compose (v1) уже встановлено: $(docker-compose --version)"
        return
    fi

    info "Встановлюю Docker Compose (плагін)..."
    pkg_install docker-compose-plugin
    ok "Docker Compose встановлено: $(docker compose version)"
}

# ---------- 3. Python >= 3.9 ----------
python_ok() {
    command_exists python3 || return 1
    python3 -c "import sys; sys.exit(0 if sys.version_info >= (${MIN_PY_MAJOR}, ${MIN_PY_MINOR}) else 1)"
}

install_python() {
    if python_ok; then
        ok "Python уже встановлено: $(python3 --version)"
    else
        info "Встановлюю Python ${MIN_PY_MAJOR}.${MIN_PY_MINOR}+..."
        case "$PKG" in
            apt)     pkg_install python3 python3-pip python3-venv ;;
            dnf|yum) pkg_install python3 python3-pip ;;
        esac

        if ! python_ok; then
            error "Версія Python у репозиторіях системи нижча за ${MIN_PY_MAJOR}.${MIN_PY_MINOR}: $(python3 --version 2>&1)."
            error "Оновіть ОС або встановіть новіший Python вручну (наприклад, через deadsnakes PPA або pyenv)."
            exit 1
        fi
        ok "Python встановлено: $(python3 --version)"
    fi

    # pip потрібен для Django
    if ! python3 -m pip --version >/dev/null 2>&1; then
        info "Встановлюю pip..."
        pkg_install python3-pip
    fi
    ok "pip: $(python3 -m pip --version)"
}

# ---------- 4. Django ----------
run_as_user() {
    if [[ "$TARGET_USER" == "root" ]]; then
        "$@"
    else
        sudo -u "$TARGET_USER" -H "$@"
    fi
}

install_django() {
    if run_as_user python3 -m django --version >/dev/null 2>&1; then
        ok "Django уже встановлено: $(run_as_user python3 -m django --version)"
        return
    fi

    info "Встановлюю Django через pip (для користувача '$TARGET_USER')..."
    local pip_args=(install --user --upgrade Django)

    local marker
    marker="$(python3 -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')/EXTERNALLY-MANAGED"
    if [[ -f "$marker" ]]; then
        pip_args+=(--break-system-packages)
    fi

    run_as_user python3 -m pip "${pip_args[@]}"
    ok "Django встановлено: $(run_as_user python3 -m django --version)"
}

# ---------- Запуск ----------
install_docker
install_docker_compose
install_python
install_django

echo
ok "Готово! Усі інструменти встановлено."
echo "  Docker:         $(docker --version 2>/dev/null || echo 'н/д')"
echo "  Docker Compose: $(docker compose version 2>/dev/null || docker-compose --version 2>/dev/null || echo 'н/д')"
echo "  Python:         $(python3 --version 2>/dev/null || echo 'н/д')"
echo "  Django:         $(run_as_user python3 -m django --version 2>/dev/null || echo 'н/д')"