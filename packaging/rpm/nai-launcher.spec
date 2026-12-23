%global debug_package %{nil}
# The MCP executable carries a Dart AOT snapshot beyond the ELF sections.
%global __brp_strip %{nil}
%global __brp_strip_comment_note %{nil}
%global __brp_strip_lto %{nil}

Name:           nai-launcher
Version:        %{launcher_version}
Release:        6%{?dist}
Summary:        NovelAI third-party creation client
License:        MIT
URL:            https://github.com/Aaalice233/Aaalice_NAI_Launcher
Source0:        nai-launcher-payload.tar
ExclusiveArch:  x86_64
Requires:       gtk3, libsecret, libayatana-appindicator-gtk3
Requires:       gstreamer1, gstreamer1-plugins-base, libepoxy, mpv-libs
Requires:       libglvnd-glx, libglvnd-egl, libglvnd-gles
Requires:       libX11, libXrandr, xdg-user-dirs, xdg-utils, hicolor-icon-theme
Suggests:       gnome-keyring, gstreamer1-plugins-good

%description
Community Linux build of the NovelAI third-party creation client,
including the local MCP command-line proxy.

%install
mkdir -p "%{buildroot}"
tar -xf "%{SOURCE0}" -C "%{buildroot}"

%files
/opt/nai-launcher
%{_bindir}/nai-launcher
%{_bindir}/nai-launcher-mcp
%{_datadir}/applications/com.aaalice.nai_launcher.desktop
%{_datadir}/icons/hicolor/*/apps/nai-launcher.png
%license %{_datadir}/licenses/nai-launcher/
