# WordPress on AWS – OpenTofu IaC
## 2110524 Cloud Computing Technologies – Midterm Project

---

## สรุปไฟล์ทั้งหมด

```
wordpress-tofu/
├── main.tf              # ทรัพยากร AWS ทั้งหมด
├── variables.tf         # ประกาศ variables
├── outputs.tf           # แสดง Elastic IP หลัง apply
├── terraform.tfvars     # ค่า public config (region, AZ, AMI, bucket)
├── private.tfvars       # password (อย่า commit ไฟล์นี้!)
├── userdata.sh.tpl      # สคริปต์ติดตั้ง WordPress บน EC2
└── .gitignore
```

---

## Step-by-Step

### Step 1 – สร้าง EC2 สำหรับรัน OpenTofu (Provisioning Instance)

1. เข้า AWS Console → EC2 → Launch Instance
2. ใช้ Ubuntu 24.04 LTS, t2.micro (free tier)
3. สร้าง IAM Role:
   - Trusted entity: **EC2**
   - Permissions: `AmazonEC2FullAccess`, `AmazonS3FullAccess`, `IAMFullAccess`, `AmazonRDSFullAccess`
4. Attach IAM Role กับ instance นี้
5. SSH เข้า instance

### Step 2 – ติดตั้ง OpenTofu บน Provisioning Instance

```bash
# ติดตั้ง OpenTofu
curl --proto '=https' --tlsv1.2 -fsSL https://get.opentofu.org/install-opentofu.sh \
  | sudo bash -s -- --install-method deb

tofu version   # ตรวจสอบ
```

### Step 3 – หา AMI ID ของ Ubuntu 24.04 ในแต่ละ Region

```bash
aws ec2 describe-images \
  --owners 099720109477 \
  --filters "Name=name,Values=ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*" \
            "Name=state,Values=available" \
  --query "sort_by(Images, &CreationDate)[-1].ImageId" \
  --output text \
  --region ap-southeast-1
```
> เปลี่ยน `--region` ตาม region ที่จะ deploy แล้วใส่ใน `terraform.tfvars`

### Step 4 – แก้ไขไฟล์ config

**terraform.tfvars** (ค่าที่ต้องแก้ทุก region):
```hcl
region              = "ap-southeast-1"         # เปลี่ยนตามที่ instructor กำหนด
availability_zone   = "ap-southeast-1a"
availability_zone_b = "ap-southeast-1b"
ami_id              = "ami-0497a974f8d5dcef8"  # จาก Step 3
bucket_name         = "wordpress-yourname-2024" # ต้อง unique ทั่ว AWS
wp_admin_email      = "your@email.com"
```

**private.tfvars** (password – อย่า commit!):
```hcl
db_password    = "YourStrongDBPass123!"
wp_admin_user  = "admin"
wp_admin_pass  = "YourStrongWPPass123!"
```

### Step 5 – Deploy

```bash
# Clone หรือ copy ไฟล์ไปที่ provisioning instance
cd wordpress-tofu/

# Initialize
tofu init

# Preview (ดูก่อนว่าจะสร้างอะไรบ้าง)
tofu plan -var-file="terraform.tfvars" -var-file="private.tfvars"

# หรือ graph
tofu graph -type=plan | dot -Tsvg > graph.svg

# Apply
tofu apply -var-file="terraform.tfvars" -var-file="private.tfvars"
```

> หลัง apply เสร็จ จะเห็น Elastic IP output เช่น:
> ```
> wordpress_elastic_ip = "13.229.xx.xx"
> wordpress_admin_url  = "http://13.229.xx.xx/wp-admin"
> ```

### Step 6 – รอ WordPress ติดตั้งเสร็จ (~5-8 นาที)

```bash
# SSH เข้า WordPress instance เพื่อดู log
ssh ubuntu@<elastic-ip>

# ดู cloud-init log
sudo tail -f /var/log/cloud-init-output.log

# ตรวจสอบ PHP version (ต้องเป็น 8.3)
php -v

# ตรวจสอบ MariaDB client version
mariadb --version
```

### Step 7 – ทดสอบ

1. เปิด browser: `http://<elastic-ip>/wp-admin`
2. Login ด้วย `wp_admin_user` / `wp_admin_pass`
3. ไป Media → Add New → อัปโหลดไฟล์
4. คลิกที่ไฟล์ที่อัปโหลด → ดู File URL → ต้องขึ้นต้นด้วย `https://s3.amazonaws.com/...`

### Step 8 – Destroy (หลัง demo)

```bash
tofu destroy -var-file="terraform.tfvars" -var-file="private.tfvars"
```

---

## หมายเหตุสำคัญ

| ข้อกำหนด | วิธีที่ใช้ |
|---|---|
| PHP 8.3 | ติดตั้งจาก Ubuntu 24.04 repo โดยตรง (ไม่ใช้ ppa:ondrej) |
| MariaDB 11.8.5 | ใช้ MariaDB official repo pinned version |
| IAM Role (ไม่ใช้ access key) | `aws_iam_role` + `aws_iam_instance_profile` |
| ไม่ใช้ remote-exec | ใช้ `user_data` + `templatefile()` |
| 3 Subnets | Public App-Inet, Private App-DB A, Private App-DB B |
| RDS ไม่มี public IP | `publicly_accessible = false` |
| Security Group | DB เปิดเฉพาะ port 3306 จาก App subnet เท่านั้น |
| Elastic IP output | แสดงใน `outputs.tf` |

---

## โครงสร้าง Network

```
VPC 172.16.0.0/16
├── Public subnet App-Inet     172.16.0.0/24  (AZ-A)  → IGW → Internet
├── Private subnet App-DB A    172.16.1.0/24  (AZ-A)  → RDS
└── Private subnet App-DB B    172.16.2.0/24  (AZ-B)  → RDS subnet group

EC2 WordPress
├── NIC 0 → Public subnet (Elastic IP attached)
└── NIC 1 → Private subnet App-DB A

RDS MariaDB
└── Private subnet App-DB A + B (no public IP)

S3 Bucket ← EC2 authenticates via IAM Role (no access key)
```
