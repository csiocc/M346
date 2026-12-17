# KN05

Eine Instanz mit drei Speicherarten: Root-Disk, separates EBS-Volume und S3-Bucket.

Dateien:

- [main.tf](main.tf): Security Group, Instanz, EBS-Volume mit Attachment, Datenquelle für den Bucket, Outputs
- [cloud-init.yaml](cloud-init.yaml): mein Template plus `awscli`
- [.gitignore](.gitignore)

[main.tf](main.tf) zeigt den Endstand nach B2. Die Kommentare `A`, `B1` und `B2` markieren, was in welchem Teil dazugekommen ist. In Teil A lief die Instanz ohne die Blöcke von B1 und B2 und ohne `awscli`.

Die Bilder mit dunklem Hintergrund zeigen Befehl und Ausgabe aus dem Terminal. `[...]` markiert eine gekürzte Stelle. Bei den Befehlen auf der Instanz ist `set -x` eingeschaltet, darum steht vor jeder Ausgabe die Zeile mit `+` und dem Befehl, der sie erzeugt hat.

Im Durchlauf vom 17.12.2026 gab es nacheinander vier Instanzen. Das Daten-Volume war ab B1 immer dasselbe.

| Schritt | Instanz-ID | Hostname | Daten-Volume |
|---|---|---|---|
| A, erste Instanz | i-0eb3c2768c735e68e | ip-172-31-0-207 | keines |
| A, nach dem Replace (danach B1) | i-0da2b0fe699f88239 | ip-172-31-6-95 | vol-04c9391a5cc4941a2 |
| B1, nach dem Replace | i-06e608f9b0cdfdf1c | ip-172-31-11-37 | vol-04c9391a5cc4941a2 |
| B2, nach dem geänderten cloud-init | i-06794f02365d0d7dc | ip-172-31-10-180 | vol-04c9391a5cc4941a2 |

## A) Das Persistenz-Experiment

Instanz und Security Group erstellt:

```
tofu init
tofu apply -auto-approve
```

Die Datei habe ich von Hand angelegt. Sie steht für Daten, die im Betrieb entstehen. Ins cloud-init gehört sie nicht, das ist Konfiguration.

![Datei von Hand anlegen](img/01-a-datei-anlegen.png)

Die Datei ist da, auf der Instanz `i-0eb3c2768c735e68e`:

![Datei vorhanden, vor dem Replace](img/02-a-datei-vorhanden.png)

Dann die Instanz ersetzt. Bei `-replace` steht die Adresse aus dem Code (`aws_instance.speicher`), nicht der Name aus dem Tag.

![tofu apply -replace](img/05-a-replace.png)

Auf der neuen Instanz `i-0da2b0fe699f88239` gibt es die Datei nicht mehr. Das Home-Verzeichnis ist im Zustand eines frischen Systems:

![Datei weg, nach dem Replace](img/06-a-datei-weg.png)

### Das verantwortliche Attribut

Im Reiter Storage der ersten Instanz steht als Root device type `EBS`. Die Root-Disk ist also ein EBS-Volume. In der Spalte «Delete on termination» steht bei ihr `Yes`:

![Reiter Storage der ersten Instanz: Delete on termination = Yes](img/03-a-storage-delete-on-termination.png)

Dasselbe steht im State unter `root_block_device`:

![State: root_block_device mit delete_on_termination = true](img/04-a-state-root-block-device.png)

### Warum verhält sich die Root-Disk flüchtig?

Die Root-Disk ist technisch ein EBS-Volume, also Blockspeicher, der auch ohne Instanz weiter bestehen könnte. Bei der Root-Disk ist aber das Attribut `DeleteOnTermination` (im State `delete_on_termination`, im GUI «Delete on termination») standardmässig auf `true` gesetzt. `tofu apply -replace` terminiert die alte Instanz, und AWS löscht dabei ihr Root-Volume gleich mit. Die neue Instanz bekommt ein neues, leeres Volume aus dem AMI, darum ist `wichtig.txt` weg.

Der Standard passt zum Prinzip «ersetzen statt reparieren»: Eine Instanz ist ein Wegwerfprodukt, und alles auf der Root-Disk (Betriebssystem, Pakete, Konfiguration) lässt sich aus AMI und cloud-init jederzeit neu herstellen. Würde das Root-Volume bleiben, läge nach jedem Ersetzen ein verwaistes 8-GB-Volume herum, das Geld kostet und das niemand mehr braucht. Bei einem Autoscaler, der täglich Instanzen ersetzt, wären das schnell sehr viele. Der Standard zwingt mich ausserdem dazu, Daten von Anfang an getrennt vom System abzulegen.

## B) Persistenter Speicher als Code

### B1) Blockspeicher: EBS-Volume anhängen

In [main.tf](main.tf) sind `aws_ebs_volume.daten` (5 GB, gp3) und `aws_volume_attachment.daten` dazugekommen. Die Availability Zone der Instanz ist fest auf `us-east-1a` gesetzt, das Volume übernimmt sie per Referenz. Ohne den festen Wert könnte AWS die Instanz bei einem Replace in eine andere Zone legen, und OpenTofu müsste das Volume dann neu und leer erstellen.

![tofu apply: Volume und Attachment erstellt](img/07-b1-apply-volume.png)

Vor dem Formatieren mit `lsblk` nachgeschaut, welche Disk die neue ist. `nvme0n1` ist die Root-Disk (8 GB, mit Partitionen), `nvme1n1` ist die neue (5 GB, ohne Partitionen). `file -s` meldet für sie nur `data`, es ist also noch kein Dateisystem drauf. Im Attachment steht `/dev/sdf`, im Betriebssystem heisst die Disk `/dev/nvme1n1`.

![lsblk vor dem Formatieren](img/08-b1-lsblk-vorher.png)

Danach von Hand auf der Instanz:

```bash
sudo mkfs.ext4 -q /dev/nvme1n1   # Dateisystem ext4 auf die leere 5-GB-Disk schreiben
sudo mkdir /data                 # Mountpunkt anlegen
sudo mount /dev/nvme1n1 /data    # Disk unter /data einhängen
echo "Kundendaten März" | sudo tee /data/wichtig.txt
```

Stand vor dem Replace, auf der Instanz `i-0da2b0fe699f88239`. Am Ende hänge ich `/data` mit `umount` wieder aus. Damit ist sicher alles auf die Disk geschrieben, bevor OpenTofu das Volume von der laufenden Instanz abhängt.

![Volume gemountet, Datei vorhanden, vor dem Replace](img/09-b1-vor-replace.png)

Instanz ersetzt:

![tofu apply -replace mit Volume](img/10-b1-replace.png)

OpenTofu zerstört und erstellt nur zwei Ressourcen: die Instanz und das Attachment. Das Attachment muss neu, weil sich `instance_id` ändert. `aws_ebs_volume.daten` kommt im Ablauf nicht vor, und der Output `volume_id` ist vorher und nachher `vol-04c9391a5cc4941a2`.

Auf der neuen Instanz `i-06e608f9b0cdfdf1c` das Volume wieder eingehängt, ohne `mkfs`:

![lsblk, mount und Inhalt von /data/wichtig.txt nach dem Replace](img/11-b1-nach-replace.png)

Die Datei ist noch da. `/data` musste ich neu anlegen, weil der Mountpunkt ein Verzeichnis auf der Root-Disk ist und mit ihr gelöscht wurde.

Im GUI sieht man den Unterschied zwischen den beiden Disks direkt nebeneinander. Die Root-Disk hat «Delete on termination» `Yes`, das Daten-Volume `No`. (Das Bild stammt von der Instanz aus B2, das Daten-Volume ist dasselbe.)

![Reiter Storage: Root-Disk Yes, Daten-Volume No](img/17-b1-storage-beide-volumes.png)

**Warum darf auf der neuen Instanz kein `mkfs` mehr ausgeführt werden?**

`mkfs` legt ein neues, leeres Dateisystem an und überschreibt dabei die Verwaltungsstrukturen des bestehenden. Die Daten wären danach nicht mehr erreichbar. Das Dateisystem liegt auf dem Volume und nicht auf der Instanz, es ist seit dem ersten `mkfs` vorhanden und kommt mit dem Volume zur neuen Instanz mit. Die neue Instanz muss es nur noch einhängen. Formatiert wird ein Volume genau einmal, solange es leer ist.

### B2) Objektspeicher: S3-Bucket

Den Bucket `kn05-christian-57630` habe ich in der AWS-Konsole von Hand erstellt (S3, Create bucket, alle Einstellungen auf Standard). In [main.tf](main.tf) steht er nur als Datenquelle `data "aws_s3_bucket" "backup"`. Dazu kommen `iam_instance_profile = "LabInstanceProfile"` bei der Instanz und das Paket `awscli` im [cloud-init.yaml](cloud-init.yaml).

![tofu plan: Datenquelle gelesen, Instanz wird ersetzt](img/12-b2-plan.png)

Der Plan liest den Bucket nur (`Read complete`), in der Summe `2 to add` zählt er nicht mit. Die Instanz wird ersetzt, weil sich `user_data` geändert hat. Das Instance Profile allein hätte kein Replace ausgelöst, davor steht nur ein `+`.

![tofu apply für B2](img/13-b2-apply.png)

Die neue Instanz `i-06794f02365d0d7dc` hat wieder eine frische Root-Disk. `/data` neu angelegt, Volume eingehängt (ohne `mkfs`), Datei in den Bucket kopiert:

![aws s3 cp und aws s3 ls](img/14-b2-s3-cp.png)

Der Bucket-Inhalt im AWS-GUI:

![Bucket-Inhalt im S3-GUI](img/16-b2-bucket-inhalt-gui.png)

Auf der Instanz habe ich keine Credentials eingerichtet. Es gibt kein Verzeichnis `~/.aws`, und `aws configure list` zeigt als Quelle der Schlüssel `iam-role`. Die Instanz tritt als Rolle `LabRole` auf, mit ihrer eigenen Instanz-ID als Sitzungsname:

![Keine Credentials auf der Instanz, Zugriff über die Rolle](img/15-b2-keine-credentials.png)

**Warum ist das Instance Profile sicherer als kopierte Credentials?**

Mit dem Instance Profile holt sich die AWS CLI kurzlebige Zugangsdaten vom Metadaten-Dienst der Instanz. Sie laufen nach ein paar Stunden von selbst ab und werden automatisch erneuert, auf der Disk ist nichts gespeichert. Kopierte Credentials wären eine Datei auf der Instanz: Wer auf die Instanz kommt oder ein Abbild der Disk in die Hände bekommt, kann sie mitnehmen und von überall her benutzen. Ausserdem wären es meine persönlichen Zugangsdaten, die Instanz könnte also alles, was ich kann, und nicht nur das, was ihre Rolle erlaubt.

## C) Einordnung: Welcher Speicher wofür?

| Erlebt in diesem KN | Speichermodell | AWS-Dienst | persistent? | Zugriffsklasse | typischer Einsatz |
|---|---|---|---|---|---|
| Root-Disk | Block | EBS (Root-Volume) | technisch ja, verhält sich aber flüchtig: wird mit der Instanz gelöscht (`delete_on_termination = true`) | Hot | Betriebssystem, installierte Pakete, Konfiguration |
| /data-Volume | Block | EBS (separates Volume) | ja, überlebt das Ersetzen der Instanz | Hot | Datenbank-Dateien, Daten einer Applikation auf einer einzelnen Instanz |
| Bucket | Objekt | S3 | ja, existiert unabhängig von jeder Instanz | Warm (S3 Standard), mit der Klasse Glacier auch Cold | Backups, Uploads, Bilder und Videos, statische Webseiten |
| Dateispeicher (nicht erlebt) | Datei | EFS (Elastic File System) | ja, existiert unabhängig von jeder Instanz | Hot (EFS Standard), selten gelesene Dateien kann EFS in die günstigere Klasse Infrequent Access verschieben (Warm) | gemeinsames Verzeichnis, das mehrere Instanzen gleichzeitig per NFS einhängen |

Ein Einsatzfall für den Dateispeicher, den die anderen zwei nicht abdecken: Mehrere Webserver hinter einem Load Balancer betreiben dieselbe bestehende Applikation (zum Beispiel ein CMS), die ihre Dateien in ein normales Verzeichnis schreibt und nichts von S3 weiss. Alle Server müssen dieselben Dateien gleichzeitig lesen und schreiben können. Ein EBS-Volume hängt immer nur an einer Instanz. S3 ist kein Dateisystem, die Applikation müsste dafür umgeschrieben werden. EFS wird auf allen Servern am gleichen Pfad eingehängt und sieht für die Applikation aus wie ein lokales Verzeichnis.

### Drei Entscheidungen

**1. Benutzer-Uploads (Profilbilder), Instanzen hinter einem Load Balancer, werden automatisch ersetzt**

S3, also Objektspeicher. Der Bucket existiert unabhängig von den Instanzen und ist von allen Instanzen hinter dem Load Balancer aus erreichbar. Auf der Root-Disk wären die Bilder beim nächsten Ersetzen weg, und ein EBS-Volume hängt nur an einer Instanz, die anderen würden die Bilder nicht sehen.

**2. Datenspeicher der MariaDB aus KN06**

Ein separates EBS-Volume, also Blockspeicher, eingehängt am Datenverzeichnis der Datenbank. Eine Datenbank ändert laufend kleine Stellen mitten in grossen Dateien und braucht dafür schnellen, wahlfreien Zugriff auf ein Dateisystem. S3 kann man nicht mounten, jeder Zugriff geht über HTTP, und ein Objekt lässt sich nur als Ganzes ersetzen und nicht stellenweise ändern. S3 passt für die Backups der Datenbank, für die laufenden Daten ist es die falsche Antwort.

**3. Jahresabschlüsse, 10 Jahre aufbewahren, praktisch nie lesen**

S3 mit einer Glacier-Speicherklasse (zum Beispiel Glacier Deep Archive), Zugriffsklasse Cold. Der Preis pro GB ist hier am tiefsten, und bei 10 Jahren Aufbewahrung zählt genau das. Der Abruf dauert Stunden und kostet extra, das stört nicht, weil die Dateien nur im Ausnahmefall (zum Beispiel bei einer Revision) gelesen werden.

### Aufräumen

Vor dem `destroy` `/data` ausgehängt, dann:

![tofu destroy](img/18-c-destroy.png)

`tofu destroy` hat vier Ressourcen entfernt: Attachment, EBS-Volume, Instanz und Security Group. Das Daten-Volume ist damit auch weg. Persistent heisst hier «überlebt die Instanz» und nicht «überlebt `tofu destroy`».

Der Bucket steht nach dem `destroy` noch, weil er in [main.tf](main.tf) nur eine Datenquelle ist und OpenTofu ihn nicht verwaltet:

![Bucket nach tofu destroy noch vorhanden](img/19-c-bucket-nach-destroy.png)

Den Bucket in der Konsole von Hand geleert (Empty) und gelöscht (Delete). Unter Buckets ist keiner mehr vorhanden:

![Keine Buckets mehr](img/20-c-buckets-leer.png)

Unter Volumes ist von KN05 nichts mehr übrig, weder das Daten-Volume `vol-04c9391a5cc4941a2` noch eine der Root-Disks. Die fünf Volumes in der Liste sind die Root-Disks der Instanzen aus KN02, KN03 und KN04, die zu diesem Zeitpunkt in meinem Lab noch liefen. Sie gehören nicht zu KN05. Man sieht das in der Spalte «Attached resources».

![Volumes nach dem Aufräumen: nur noch die Root-Disks aus KN02 bis KN04](img/21-c-volumes-nach-destroy.png)
