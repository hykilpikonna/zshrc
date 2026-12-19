# Nushell rc for this repository.
#
# Load it from Nushell's user autoload directory via the installer:
#   nu -n install-nushell.nu
# or source it directly from config.nu:
#   source /path/to/zshrc/nushell/rc.nu
#
# Mirrors fish/rc.fish with static top-level includes. Each include is
# self-contained and must stay in sync with the fish module order.

source includes/core.nu
source includes/commands.nu
source includes/navigation.nu
source includes/session.nu
source includes/git.nu
source includes/dotenv.nu
source includes/prompt.nu
source includes/sync.nu
source includes/final.nu
