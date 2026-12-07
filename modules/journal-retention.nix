{
  environment.etc."systemd/journald.conf.d/60-retention.conf".text = ''
    [Journal]
    SystemMaxUse=1G
    MaxRetentionSec=14day
    MaxFileSec=1day
  '';
}
