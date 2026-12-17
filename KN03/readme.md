# KN03

Dateien:

- A2: [a2/main.tf](a2/main.tf)
- B: [b/main.tf](b/main.tf), [b/cloud-init-template.yaml](b/cloud-init-template.yaml)
- D: [d/review-config-korrigiert.tf](d/review-config-korrigiert.tf)
- [.gitignore](.gitignore)

OpenTofu behandelt alle `.tf`-Dateien in einem Ordner als ein Projekt. A2, B und die korrigierte Datei aus D liegen darum in eigenen Ordnern, jeder mit eigenem State. Teil C hat keine eigenen Dateien, er arbeitet mit der Umgebung aus dem Ordner `b`.

## A) Setup und der Zyklus

### A1) Werkzeuge einrichten

- OpenTofu installiert

```
sudo snap install --classic opentofu
tofu -version
```

![tofu -version](img/01-tofu-version.png)

- Learner Lab gestartet, unter AWS Details bei AWS CLI auf Show geklickt und den Block mit `aws_access_key_id`, `aws_secret_access_key` und `aws_session_token` nach `~/.aws/credentials` kopiert   nano ~/.aws/credentials ( ALT+T löschen, CTRL+O speichern CTRL+x exit)
- [.gitignore](.gitignore) im Ordner KN03 angelegt, sie gilt auch für die Unterordner

Die Zugangsdaten stehen in keiner `.tf`-Datei. Der Provider liest sie aus `~/.aws/credentials`, und diese Datei liegt ausserhalb des Repos. Was einmal im Git ist, bleibt in der History und wird mit jedem Klon weitergegeben.

### A2) Der Zyklus mit einer einzigen Ressource

[a2/main.tf](a2/main.tf) enthält den `terraform`-Block, den Provider mit Region `us-east-1` und die Security Group `KN03-SG-Christian` mit Port 22 und 80 eingehend.

- `tofu init` lädt den AWS-Provider in den Ordner `.terraform/` (Version 6.74.0, rund 780 MB) und schreibt `.terraform.lock.hcl`. Dort steht, welche Provider-Version verwendet wird.

```
cd a2
tofu init
tofu plan
```

- erster Plan: eine Ressource wird erstellt. Werte, die erst AWS vergibt, stehen als `(known after apply)` da, zum Beispiel die ID.

![erster Plan mit + create](img/02-a2-plan-create.png)

- `tofu apply`. Den Plan habe ich vorher mit `tofu plan` gelesen, `-auto-approve` überspringt nur die Rückfrage.

```
tofu apply -auto-approve
```

- Kontrolle im GUI: die Security Group ist da

![Security Group im GUI](img/03-a2-sg-gui.png)

Im GUI steht bei Outbound rules count 0. Wenn man eine Security Group von Hand anlegt, ist ausgehend automatisch alles erlaubt. OpenTofu entfernt diese Standardregel, wenn im Code kein `egress`-Block steht. In Teil B habe ich sie darum hingeschrieben.

- `tofu plan` direkt nach dem `apply`

![Plan nach apply: No changes](img/04-a2-plan-no-changes.png)

- Beschreibung von Port 22 von `SSH` auf `SSH-Login` geändert, dann `tofu plan`

![Plan mit update in-place](img/05-a2-plan-update.png)

Die Änderung wird mit `~ update in-place` angezeigt. Die Security Group bleibt bestehen und behält ihre ID. Innerhalb von `ingress` wird die alte Regel entfernt (`-`) und mit der neuen Beschreibung wieder hinzugefügt (`+`), die Regel für Port 80 bleibt unverändert. Unten steht `0 to add, 1 to change, 0 to destroy`. Diese Änderung habe ich nicht angewendet und danach wieder zurückgenommen.

- `tofu destroy`, im GUI ist die Security Group weg

```
tofu destroy -auto-approve
```

![Security Group im GUI nicht mehr vorhanden](img/06-a2-sg-weg-gui.png)

**Was zeigt `tofu plan` direkt nach einem erfolgreichen `apply`?**

`No changes. Your infrastructure matches the configuration.` OpenTofu vergleicht bei jedem Plan den Zielzustand im Code mit dem, was in AWS vorhanden ist. Nach dem `apply` stimmt beides überein, also gibt es nichts zu tun. Ich kann `apply` beliebig oft ausführen und es bleibt bei genau einer Security Group (Idempotenz).

Ein Bash-Skript mit CLI-Befehlen ist imperativ. Es beschreibt Schritte und keinen Zustand. Beim zweiten Lauf würde `aws ec2 create-security-group` nochmals ausgeführt und mit einem Fehler abbrechen, weil es den Namen schon gibt. Bei Ressourcen ohne eindeutigen Namen, zum Beispiel Instanzen, hätte man danach zwei davon. Das Skript weiss nicht, was schon existiert. Dieses Prüfen müsste ich selbst hineinprogrammieren.

## B) Instanz, Security Group und cloud-init als Code

### B1) Die Konfiguration

[b/main.tf](b/main.tf) enthält alles in einer Datei:

- Security Group `KN03-SG-Christian-B` mit Port 22 und 80 eingehend, ausgehend alles. Bei den Screenshots hiess sie noch `KN03-SG-Christian` wie in A2. Weil AWS einen Namen pro VPC nur einmal erlaubt, konnten A2 und B so nicht gleichzeitig existieren, darum hat sie jetzt einen eigenen Namen.
- Instanz mit Ubuntu Server 26.04 (`ami-02fffd5f990bcc920`, dieselbe AMI wie in KN02) und Typ `t3.micro`
- `user_data = file("cloud-init-template.yaml")`, das ist mein Template aus KN02. Es gibt kein Key Pair, die Schlüssel kommen aus dem cloud-init.
- die Instanz verweist mit `aws_security_group.kn03.id` auf die Security Group
- Output `public_ip`

```
cd b
tofu init
tofu plan
tofu apply -auto-approve
```

![apply mit Output](img/07-b1-apply.png)

![Instanz im GUI](img/11-b1-instanz-gui.png)

Die IP-Adressen in dieser Doku stammen von den dokumentierten Läufen. Jede neue Instanz bekommt eine neue IP, die aktuelle zeigt `tofu output public_ip`.

Testfälle:

| Benutzer | Schlüssel | Woher kommt der Schlüssel | Erwartet |
|---|---|---|---|
| csi | christian1 | cloud-init | Login funktioniert |
| ubuntu | christian1 | nirgends hinterlegt, es gibt kein Key Pair | Login abgelehnt |

- csi mit christian1

```
ssh -i ~/.ssh/christian1.pem csi@18.234.223.121
```

![SSH-Login als csi](img/08-b1-ssh-login.png)

- ubuntu mit christian1

```
ssh -o BatchMode=yes -i ~/.ssh/christian1.pem ubuntu@18.234.223.121
```

![ubuntu abgelehnt](img/09-b1-ssh-ubuntu-denied.png)

- cloud-init hat gegriffen: Den Benutzer csi gibt es nur wegen des cloud-init, und Status und Log zeigen den Durchlauf.

```
ssh -i ~/.ssh/christian1.pem csi@18.234.223.121 'cloud-init status --long; sudo grep "Cloud-init v" /var/log/cloud-init-output.log'
```

![cloud-init Status und Log](img/10-b1-cloud-init.png)

**Wie weiss OpenTofu, dass es die Security Group vor der Instanz erstellen muss?**

Die Instanz verwendet `aws_security_group.kn03.id`. Aus solchen Referenzen baut OpenTofu einen Abhängigkeitsgraphen. Die ID gibt es erst, wenn AWS die Security Group erstellt hat, also kommt zuerst die Security Group und dann die Instanz. Die Reihenfolge in der Datei spielt dabei keine Rolle. Beim `destroy` läuft es umgekehrt, zuerst die Instanz und dann die Security Group. Beides sieht man in der Ausgabe von `apply` und `destroy`.

### B2) Ändern oder ersetzen

- Änderung 1: Tag `Name` der Instanz von `KN03-Christian` auf `KN03-Christian-Web`

![Plan Tag-Änderung](img/12-b2-plan-tag.png)

Der Plan zeigt `~ update in-place` und `0 to add, 1 to change, 0 to destroy`. Die Instanz behält ID und IP. Das `apply` dauerte 3 Sekunden.

- Änderung 2: in [b/cloud-init-template.yaml](b/cloud-init-template.yaml) das Paket nginx ergänzt

![Plan cloud-init-Änderung](img/13-b2-plan-cloud-init.png)

Der Plan zeigt `-/+ destroy and then create replacement` und `1 to add, 0 to change, 1 to destroy`. Hinter `user_data` steht `# forces replacement`. Fast alle Attribute werden zu `(known after apply)`, auch `id` und `public_ip`.

Nach dem `apply` hatte die Instanz eine neue ID und die neue IP 3.89.118.254. nginx läuft:

```
ssh -i ~/.ssh/christian1.pem csi@3.89.118.254 'systemctl is-active nginx; curl -sI localhost | head -n 3'
```

![nginx läuft](img/15-b2-nginx.png)

**Warum führt die cloud-init-Änderung zu `destroy and then create replacement`, die Tag-Änderung aber nur zu `update in-place`?**

Ein Tag ist eine Beschriftung. AWS kann ihn an der laufenden Instanz ändern, auf der Instanz selbst passiert nichts. cloud-init läuft dagegen nur beim ersten Boot einer Instanz. Geändertes User data hätte auf einer bestehenden Instanz keine Wirkung, nginx würde nie installiert. Damit die neue Konfiguration wirklich läuft, muss eine neue Instanz zum ersten Mal booten, also wird die alte zerstört und eine neue erstellt. Das ist ein grundsätzlich anderer Eingriff: neue ID, neue IP, und alles, was auf der Disk der alten Instanz lag, ist weg. Darum liest man den Plan, bevor man bestätigt.

Dazu eine Beobachtung: Der aktuelle AWS-Provider (6.74.0) ersetzt die Instanz bei geändertem `user_data` nur, wenn `user_data_replace_on_change = true` gesetzt ist. Ohne diese Zeile plant er ein `update in-place`. Er würde die Instanz stoppen, das User data austauschen und sie wieder starten, cloud-init würde aber nicht mehr laufen. Die Gegenprobe mit auskommentierter Zeile:

![Plan ohne user_data_replace_on_change](img/14-b2-plan-ohne-replace.png)

## C) Zerstören ohne Angst

### C1) Alles weg, alles wieder da

- alles zerstört

```
tofu destroy -auto-approve
```

![destroy](img/17-c1-destroy.png)

- im GUI sind beide KN03-Instanzen `Terminated` (die erste stammt vom Ersetzen in B2). Terminierte Instanzen bleiben noch eine Weile in der Liste stehen. Die Security Group ist ebenfalls weg.

![GUI nach destroy](img/16-c1-alles-weg-gui.png)

- mit einem Befehl wiederhergestellt

```
time tofu apply -auto-approve
```

![apply mit Zeitmessung](img/18-c1-apply-zeit.png)

| | Zeit |
|---|---|
| Wiederherstellung per Code | 24 Sekunden für `tofu apply`, meine aktive Arbeit war ein Befehl. cloud-init war 35 Sekunden nach dem Boot fertig, nach rund einer Minute lief alles wieder. |
| Schätzung für das GUI | 5 bis 10 Minuten: Security Group mit zwei Regeln anlegen, AMI und Instanztyp wählen, cloud-init ins Feld User data kopieren, starten |

Per Code ist die Umgebung in einem Bruchteil der Zeit wieder da, und ich muss dabei nichts wissen oder entscheiden. Wichtiger als die Zeit ist, dass das Ergebnis jedes Mal gleich ist. Im GUI könnte ich eine Regel vergessen, die falsche AMI erwischen oder ein altes cloud-init einfügen und würde es vielleicht erst später merken. Die `main.tf` liegt im Git, damit ist auch nachvollziehbar, was wann geändert wurde.

### C2) State verstehen

- Instanz im GUI von Hand terminiert

![Instanz im GUI terminieren](img/19-c2-terminate-gui.png)

- danach `tofu plan`

![Plan nach Drift](img/20-c2-plan-drift.png)

OpenTofu meldet `Objects have changed outside of OpenTofu` und `aws_instance.kn03 has been deleted`. Es schlägt vor, die Instanz neu zu erstellen (`1 to add`). Die Security Group ist noch da und bleibt unverändert.

**Woher weiss OpenTofu, dass die Instanz fehlt?**

Im State steht, dass zu `aws_instance.kn03` die Instanz mit der ID `i-0b3f231642c1d7e9a` gehört. Vor jedem Plan fragt OpenTofu bei AWS den aktuellen Zustand aller Ressourcen aus dem State ab, das sind die Zeilen `Refreshing state...`. AWS meldet, dass es diese Instanz nicht mehr gibt. Im Code steht sie aber weiterhin, also plant OpenTofu, sie neu zu erstellen.

- repariert mit `tofu apply`, ein weiterer `tofu plan` zeigt danach wieder `No changes`

```
tofu apply -auto-approve
```

![apply nach Drift](img/21-c2-apply-repariert.png)

**Zwei Gründe, warum `terraform.tfstate` nicht ins Git-Repository gehört**

1. Im State stehen alle Attribute aller Ressourcen im Klartext: Account-ID, IP-Adressen, das ganze User data und später auch Passwörter, zum Beispiel von Datenbanken. Im Git wäre das für alle mit Zugriff auf das Repo lesbar und bliebe in der History.
2. Der State ändert sich bei jedem `apply` und gehört zu genau einer echten Umgebung. Im Git gäbe es schnell veraltete oder widersprüchliche Kopien, etwa nach einem Merge oder wenn zwei Personen gleichzeitig arbeiten. Mit einem falschen State legt OpenTofu Ressourcen doppelt an oder löscht die falschen. In Teams legt man ihn darum in ein Remote-Backend mit Sperre.

Geht der State verloren, kennt OpenTofu seine Ressourcen nicht mehr. Ein `apply` würde alles nochmals anlegen und ein `destroy` nichts mehr finden. Die alten Ressourcen müsste ich von Hand im GUI suchen und löschen.

Wenn ich die Umgebung nicht brauche, baue ich sie mit `tofu destroy` ab, damit sie kein Budget braucht. Mit `tofu apply` im Ordner `b` ist sie in einer Minute wieder da.

## D) KI-Review

Analysiert habe ich die Datei `review-config.tf` aus dem Auftrag, ohne sie auszuführen. Die korrigierte Fassung ist [d/review-config-korrigiert.tf](d/review-config-korrigiert.tf), geprüft mit `tofu validate`.

### Kritisch

1. Zugangsdaten stehen im Code (`access_key` und `secret_key` im Provider-Block).
   - Begründung: Die Datei liegt im Repo. Wer das Repo lesen kann, hat damit Zugriff auf den AWS-Account, und aus der Git-History verschwinden die Schlüssel nicht mehr. Öffentliche Repos werden automatisch nach solchen Schlüsseln durchsucht. Ein Schlüssel, der mit `AKIA` beginnt, ist ausserdem ein dauerhafter Schlüssel und läuft nicht von selbst ab wie die Session-Tokens im Learner Lab.
   - Korrektur: Beide Zeilen löschen. Der Provider liest die Zugangsdaten aus `~/.aws/credentials`. Die Schlüssel gelten als geleakt und müssen in AWS deaktiviert und ersetzt werden.

2. Port 3306 ist für `0.0.0.0/0` offen.
   - Begründung: Die Datenbank ist aus dem ganzen Internet erreichbar. Solche Ports werden laufend gescannt, dann folgen Passwortversuche oder Angriffe auf Lücken im Datenbankdienst. Eine Datenbank ist nie öffentlich erreichbar.
   - Korrektur: Als Quelle die Security Group des Webservers angeben (`security_groups = [aws_security_group.web_sg.id]`) oder das interne Subnetz. Dann erreichen nur noch die eigenen Server die Datenbank.

### Hoch

3. Port 22 ist für `0.0.0.0/0` offen.
   - Begründung: Auf einer Übungsinstanz ist das vertretbar. Auf einem Datenbank-Server mit echten Daten sollte SSH nicht aus dem ganzen Internet erreichbar sein, jeder offene Port ist Angriffsfläche.
   - Korrektur: SSH nur von der eigenen IP erlauben. In der korrigierten Datei gibt es dafür die Variable `admin_cidr` ohne Standardwert.

4. Es gibt keinen Zugang zur Instanz und keine Datenbank darauf (weder `key_name` noch `user_data`).
   - Begründung: Port 22 ist zwar offen, aber auf der Instanz ist kein Public Key hinterlegt, es kann sich niemand anmelden. Installiert wird auch nichts. Der «Datenbank-Server» ist ein leeres Betriebssystem, auf Port 3306 antwortet kein Dienst.
   - Korrektur: `user_data` mit einer cloud-init-Datei, die Benutzer und SSH-Schlüssel anlegt. In dieselbe Datei gehört die Installation der Datenbank.

### Funktioniert bei uns nicht

5. Region `eu-central-1`.
   - Begründung: Das Learner Lab läuft in `us-east-1`, in `eu-central-1` haben wir keine Berechtigungen. Das `apply` würde daran scheitern.
   - Korrektur: `region = "us-east-1"`.

6. AMI `ami-0c55b159cbfafe1f0`.
   - Begründung: AMI-IDs gelten pro Region. Diese ID kommt aus älteren Terraform-Tutorials, in `us-east-1` gibt es sie nicht (mit einer `aws_ami`-Datenquelle geprüft: keine Treffer). Eine AMI aus einem alten Tutorial wäre zudem ein veraltetes Betriebssystem ohne aktuelle Sicherheitsupdates.
   - Korrektur: aktuelle AMI für die richtige Region nachschlagen, hier Ubuntu Server 26.04 in `us-east-1` (`ami-02fffd5f990bcc920`).

### Niedrig

7. Instanztyp `t2.micro`.
   - Begründung: Das ist die alte Generation. `t3.micro` hat zwei statt einer vCPU und kostet etwa gleich viel.
   - Korrektur: `instance_type = "t3.micro"`.

8. Die Security Group hat keinen Tag `Name`.
   - Begründung: Im GUI ist sie in der Liste schlechter zu finden. Auf Funktion und Sicherheit hat das keinen Einfluss.
   - Korrektur: `tags` ergänzt.

Kein Fehler ist die `egress`-Regel. Ausgehend alles zu erlauben ist üblich, die Instanz braucht das für Updates und Pakete.

Die Aussage «Läuft doch» stimmt bei uns nicht einmal technisch, wegen Region und AMI. Die beiden kritischen Punkte hätte aber auch ein erfolgreiches `apply` nicht gezeigt. Man findet sie nur, wenn man den Code oder den Plan liest.
