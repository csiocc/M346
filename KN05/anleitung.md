# KN05: Durchlauf von Hand

## 1. Bucket von Hand anlegen

In der AWS-Konsole: S3, Create bucket, Name `kn05-christian-57630`, alles andere auf Standard. Ohne Bucket bricht `tofu plan` ab, weil die Datenquelle nichts findet.

Falls der Name nach dem Löschen noch gesperrt ist: andere Zahl nehmen und sie in [main.tf](main.tf) bei `data "aws_s3_bucket"` eintragen.

## 2. Infrastruktur erstellen

```bash
cd ~/repos/TBZ/Modul346/KN05
tofu apply
```

Lies den Plan, bevor du `yes` tippst: 4 Ressourcen (Security Group, Instanz, Volume, Attachment), der Bucket wird nur gelesen. Bei `InvalidClientTokenId` sind die Lab-Credentials abgelaufen.

## 3. Einloggen und Disks anschauen

```bash
ssh -i ~/.ssh/christian1.pem csi@$(tofu output -raw public_ip)
lsblk
```

`nvme0n1` mit 8 GB und Partitionen ist die Root-Disk. `nvme1n1` mit 5 GB ohne Partitionen ist dein Daten-Volume.

## 4. Formatieren, mounten, zwei Dateien anlegen

```bash
sudo mkfs.ext4 /dev/nvme1n1
sudo mkdir /data
sudo mount /dev/nvme1n1 /data
echo "Kundendaten März" | sudo tee /data/wichtig.txt   # auf dem Daten-Volume
echo "Kundendaten März" > ~/wichtig.txt                # auf der Root-Disk
hostname
```

Merk dir den Hostnamen, er ist nach dem Replace ein anderer.

## 5. Aushängen und Instanz ersetzen

```bash
sudo umount /data
exit
tofu apply -replace="aws_instance.speicher"
```

Im Plan steht `2 to add, 2 to destroy`: Instanz und Attachment. `aws_ebs_volume.daten` kommt nicht vor, und der Output `volume_id` bleibt gleich.

## 6. Auf der neuen Instanz nachschauen

```bash
ssh -i ~/.ssh/christian1.pem csi@$(tofu output -raw public_ip)
hostname
cat ~/wichtig.txt        # weg: Root-Disk wurde mit der alten Instanz gelöscht
lsblk                    # nvme1n1 ist da, aber nicht gemountet
sudo mkdir /data
sudo mount /dev/nvme1n1 /data    # ohne mkfs!
cat /data/wichtig.txt    # noch da
```

Falls SSH sofort nach dem Replace abgelehnt wird, warte eine halbe Minute, die Instanz bootet noch.

## 7. In den Bucket kopieren

```bash
ls ~/.aws                # gibt es nicht: keine Credentials auf der Instanz
aws s3 cp /data/wichtig.txt s3://kn05-christian-57630/
aws s3 ls s3://kn05-christian-57630/
```

Der Zugriff läuft über das Instance Profile. Schau danach im S3-GUI nach, ob die Datei im Bucket liegt.

## 8. Aufräumen

```bash
sudo umount /data
exit
tofu destroy
```

Danach den Bucket in der Konsole leeren (Empty) und löschen (Delete). `tofu destroy` lässt ihn stehen, weil er nur Datenquelle ist.

Zwei Stellen lohnen einen Blick ins GUI, solange die Instanz läuft: im Reiter Storage steht bei der Root-Disk «Delete on termination: Yes» und beim Daten-Volume «No». Das ist die Antwort auf die Kernfrage von Teil A.
