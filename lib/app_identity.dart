/// Stable identity values for the Black Spirit Life public application.
///
/// The portable planner document marker intentionally remains
/// `BDO Craft Planner`; it describes the compatible document format rather
/// than the installed application's writable identity.
abstract final class AppIdentity {
  static const baseProductName = 'Black Spirit Life';
  static const productName = 'Black Spirit Life';
  static const localBeta = bool.fromEnvironment('BSL_LOCAL_BETA');
  static const displayName = localBeta ? '$productName - Beta' : productName;
  // Only standalone previews use a sandbox. The installed local Beta shares
  // the normal profile and its single-writer lease, never the public updater.
  static const isolatedProfile =
      !localBeta && bool.fromEnvironment('BSL_MARKET_TRIAL');
  static const profileFolder = localBeta
      ? 'BSL Local Beta'
      : 'BSL Lantern 9 Trial 20261222';

  // Recognize a private runner, including the previous local Beta, so mixing
  // an old executable with a new payload cannot split the saves again.
  static bool hasPrivatePaths(Map<String, String> environment) {
    final documents = environment['BSL_DOCUMENTS_DIR'] ?? '';
    if (!documents.endsWith('\\$profileFolder\\Data')) return false;
    final root = documents.substring(0, documents.length - r'\Data'.length);
    return environment['LOCALAPPDATA'] == '$root\\Local' &&
        environment['APPDATA'] == '$root\\Roaming';
  }

  static const releaseChannel = 'win-x64-stable';
  static const applicationVersion = '0.1.26';

  /// About remains implemented and verified, but its navigation entry stays
  /// hidden until a later product update explicitly enables it.
  static const showAboutDestination = false;

  /// Regular installations use schema-based one-time setup. An application
  /// update does not reopen already completed setup questions.
  static const repeatFullSetupEveryApplicationVersion = false;

  /// A public installation always creates its own clean personal profile.
  /// Older Beta/Avalonia data remains untouched and can only be brought in by
  /// an explicit user-driven import flow after setup.
  static const importFormerProfilesOnFirstLaunch = false;

  /// Installed Beta 3 exposed native heap corruption during an in-process
  /// Velopack update check. Keep updater operations outside the planner until
  /// they have been isolated and verified against an installed profile.
  static const inProcessBetaUpdatesEnabled = false;

  /// Manager/check/download/apply work runs in a disposable helper process,
  /// so a native updater fault cannot terminate the planner.
  static const outOfProcessBetaUpdatesEnabled = !localBeta && !isolatedProfile;

  /// Session-unlocked Editor Settings preview of the sidebar update spirit.
  /// It never contacts the feed, downloads, installs or restarts.
  static const developerUpdateTestEnabled = true;

  /// Permanent Velopack ownership identity for the public application.
  /// This must remain distinct from every settings and cache directory name.
  static const installerPackageId = 'BlackSpiritLife.App';
  static const stableInstallerPackageId = installerPackageId;
  static const liveBetaInstallerPackageId = 'BlackSpiritLife.App.LiveBeta';
  static const formerInstallerPackageId = 'BlackSpiritLife.App.Beta';

  /// Writable identities remain explicit so prior test builds can coexist.
  static const stateDirectoryName = 'Black Spirit Life';
  static const stableStateDirectoryName = 'Black Spirit Life';
  static const liveBetaStateDirectoryName = 'Black Spirit Life Live Beta';
  static const localCacheDirectoryName = 'Black Spirit Life';
  static const stableLocalCacheDirectoryName = 'Black Spirit Life';
  static const liveBetaLocalCacheDirectoryName = 'Black Spirit Life Live Beta';
  static const formerLocalCacheDirectoryName = 'Black Spirit Life Beta';

  /// Non-personal marker left after an explicitly requested uninstall wipe.
  /// It prevents an untouched legacy profile from silently repopulating the
  /// next fresh installation.
  static const intentionalResetMarkerFileName =
      '.black-spirit-life-intentional-reset.json';

  /// Former test identity kept only for separation and path protection. The
  /// public application never imports it automatically.
  static const formerStateDirectoryName = 'Black Spirit Life Beta';

  static const windowsExecutableName = 'BlackSpiritLife.exe';
  static const windowsUpdaterHelperName = 'BlackSpiritLifeUpdater.exe';
  static const appIconAssetPath = 'assets/app/black_spirit_life_icon.png';
}
