#ubuntu 22
```
sudo nano /etc/systemd/system/plusclouds-on-boot.service
```

Copy and paste the plusclouds-on-boot.service inside.

Then;
```
sudo systemctl enable plusclouds-on-boot.service
sudo systemctl daemon-reload
sudo systemctl start plusclouds-on-boot.service
```
