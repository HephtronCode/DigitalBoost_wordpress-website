# Building a Resilient WordPress Site for DigitalBoost

## Mission

To design and deploy a highly available, scalable, and secure WordPress infrastructure on AWS. We are building an enterprise-grade system that can grow with client demand and withstand component failures.

## Table of Contents

- [Architecture Overview](#architecture-overview)
- [Phased Roadmap](#phased-roadmap)
- [Phase 1: Network Foundation](#phase-1-network-foundation)
- [Phase 2: Security Layer](#phase-2-security-layer)
- [Phase 3: Data Layer](#phase-3-data-layer)
- [Phase 4: Application Layer](#phase-4-application-layer)

## Architecture Overview

- **VPC, Subnets, NAT Gateway (The Foundation):** We build a private "data center" in the cloud, with public areas for the Load Balancer and private areas for web servers and the database to reduce the attack surface.
- **MySQL RDS (The Managed Database):** We use RDS to let AWS handle patching, backups, and failover, so we can focus on the application.
- **EFS (The Shared Brain):** A shared network drive that all web servers connect to, ensuring that files like user uploads are accessible to all instances.
- **ALB & Auto Scaling Group (The Dynamic Duo):** The Application Load Balancer distributes traffic, and the Auto Scaling Group manages the number of servers based on traffic, providing scalability and self-healing.

## Phased Roadmap

1.  **Phase 1:** Network Foundation (VPC, Subnets, IGW, Route Tables, NAT Gateway)
2.  **Phase 2:** Security Layer (Security Groups)
3.  **Phase 3:** Data Layer (EFS for files, RDS for database)
4.  **Phase 4:** Application Layer (Launch Template with User Data)
5.  **Phase 5:** Elasticity Layer (ALB and Auto Scaling Group)
6.  **Phase 6:** Final Configuration & Testing (DNS, WordPress Setup, Load Testing)

---

## Phase 1: Network Foundation

**Objective:** Create a Virtual Private Cloud (VPC) to provide a logically isolated section of the AWS Cloud.

**Steps:**

1.  Navigate to the **VPC Dashboard** in the AWS Management Console.
2.  Click **Your VPCs** > **Create VPC**.
3.  Select **VPC and more**.

    - **Name tag auto-generation:** `DigitalBoost-VPC`
    - **IPv4 CIDR block:** `10.0.0.0/16`
    - **Availability Zones (AZs):** `2`
    - **Number of public subnets:** `2`
    - **Number of private subnets:** `2`
    - **NAT gateways:** `1 per AZ`
    - **VPC endpoints:** `None`
    - **DNS options:** Enable both DNS hostname and DNS resolution.

    ![image](./img/01.png)
    ![image](./img/02.png)
    ![image](./img/03.png)

---

## Phase 2: Security Layer

**Objective:** Create Security Groups to control traffic flow using the Principle of Least Privilege.

### Step 1: Create Security Groups

#### 1. Load Balancer Security Group (ALB-SG)

1.  Navigate to **EC2 Dashboard > Security Groups**.
2.  Click **Create security group**.
    - **Security group name:** `DigitalBoost-ALB-SG`
    - **Description:** Allows web traffic (HTTP/S) from the internet.
    - **VPC:** `DigitalBoost-VPC`
3.  **Inbound Rules:**
    - **HTTP:** Port 80, Source `0.0.0.0/0`
    - **HTTPS:** Port 443, Source `0.0.0.0/0`
4.  Leave outbound rules at the default (Allow all).
5.  Click **Create security group**.

    > **Note:** Copy the Group ID (e.g., `sg-0123...`) and save it. This will be referred to as `ALB_SG_ID`.

    ![image](./img/04.png)
    ![image](./img/05.png)
    ![image](./img/06.png)
    ![image](./img/07.png)
    ![image](./img/08.png)

#### 2. Web Server Security Group (WebApp-SG)

1.  Navigate to **EC2 Dashboard > Security Groups**.
2.  Click **Create security group**.
    - **Security group name:** `DigitalBoost-WebApp-SG`
    - **Description:** Allows HTTP from ALB and NFS for EFS.
    - **VPC:** `DigitalBoost-VPC`
3.  **Inbound Rules:**
    - **HTTP:** Port 80, Source `DigitalBoost-ALB-SG`
    - **NFS:** Port 2049, Source `DigitalBoost-WebApp-SG`
4.  Click **Create security group**.

    ![image](./img/09.png)
    ![image](./img/10.png)

---

## Phase 3: Data Layer

### Step 1: Create an Elastic File System (EFS)

**Objective:** Create a shared network file system for all WordPress instances.

1.  Navigate to the **EFS Dashboard**.
2.  Click **Create file system**.
    - **Name:** `DigitalBoost-EFS`
    - **VPC:** `DigitalBoost-VPC`
    - **Storage class:** `Standard`
3.  **Set Up Mount Targets:**

    - For each Availability Zone, remove the mount target in the public subnet.
    - In the private subnet row, remove the default security group and add `DigitalBoost-WebApp-SG`.

    > **Checklist:**
    >
    > - Two mount targets total.
    > - Both in private subnets.
    > - Both using the `WebApp-SG` security group.

    ![image](./img/11.png)
    ![image](./img/12.png)

### Step 2: Create the RDS MySQL Database

**Objective:** Launch a secure, managed MySQL database.

1.  Navigate to the **RDS Dashboard**.
2.  Click **Create database**.
3.  Select **Standard Create** and **MySQL**.
4.  **Template:** `Free tier`
5.  **Settings:**
    - **DB instance identifier:** `DigitalBoost-DB`
    - **Master username:** `admin`
    - **Master password:** Set a strong password.
6.  **Connectivity:**

    - **VPC:** `DigitalBoost-VPC`
    - **Public access:** `No`
    - **VPC security group:** Create a new group named `DigitalBoost-DB-SG` with one inbound rule:
      - **Type:** `MySQL/Aurora`
      - **Port:** `3306`
      - **Source:** `DigitalBoost-WebApp-SG`

    ![image](./img/13.png)
    ![image](./img/14.png)
    ![image](./img/15.png)
    ![image](./img/16.png)

---

## Phase 4: Application Layer

### Step 1: Create an IAM Role for EC2

**Objective:** Create an IAM role that grants the necessary permissions to the EC2 instances.

1.  Navigate to the **IAM Dashboard**.
2.  Click **Roles > Create role**.
3.  **Trusted entity type:** `AWS service`
4.  **Use case:** `EC2`
5.  **Permissions:**
    - `AmazonSSMManagedInstanceCore`
    - `AmazonEFSClientFullAccess`
6.  **Role name:** `DigitalBoost-EC2-Role`
7.  Click **Create role**.

    ![image](./img/17.png)
    ![image](./img/18.png)
    ![image](./img/19.png)

### Step 2: Customize the User Data Script for EFS

**Objective:** Update the User Data script to mount the EFS file system.

1.  Create a new file named `wordpress-userdata.sh`.
2.  Copy the contents of `UserData_ALB_ASG.txt` into it.
3.  Find and replace the following line with your EFS DNS name:

    ```bash
    echo "fs-07d0a7f8f87044530.efs.eu-west-2.amazonaws.com:/ /var/www/html nfs4 defaults,_netdev 0 0" >> /etc/fstab
    ```

    ![image](./img/20.png)
    ![image](./img/21.png)

### Step 3: Create the Launch Template

**Objective:** Create a template for launching perfectly configured WordPress web servers.

**Task:**

1.  Navigate to the **EC2 Dashboard**.
2.  On the left pane, scroll down and click **Launch Templates**.
3.  Click **Create launch template**.

    ![image](./img/22.png)

    ![image](./img/23.png)

4.  **Name and description:**
    - **Launch template name:** `DigitalBoost-WordPress-Template`
    - **Template version description:** `Initial version with Apache, PHP, and EFS mount`
5.  **Application and OS Images (Amazon Machine Image):**
    - Search for and select **Amazon Linux 2 AMI**. Ensure it's the `x86_64` architecture.
6.  **Instance type:**
    - Select `t2.micro` (or `t3.micro`), as it is Free Tier eligible.
7.  **Key pair (login):**
    - Crucially, select **Do not include in launch template.** We will be using Session Manager (thanks to our IAM Role) to connect, which is far more secure than using SSH keys.
8.  **Network settings:**
    - **Subnet:** Select **Don't include in launch template**. We will specify the subnets in the Auto Scaling Group itself, as it needs to know which subnets to launch instances into.
    - **Security groups:** Select your `DigitalBoost-WebApp-SG`.
9.  **Advanced details:**
    - Expand this section.
    - Scroll down to **IAM instance profile**. Select the `DigitalBoost-EC2-Role` you created earlier.
    - Scroll to the very bottom to the **User data** field.
    - Open your customized `wordpress-userdata.sh` file, copy its entire content, and paste it into this box.
10. Review all the settings and click **Create launch template**.

    ![image](./img/24.png)

    ![image](./img/25.png)

    ![image](./img/26.png)

    ![image](./img/27.png)

    > You have now created a perfect, reusable blueprint for launching a WordPress server.

    ![image](./img/28.png)

---

## Phase 5: The Elasticity Layer (ALB & ASG)

**Objective:** To create an Application Load Balancer (ALB) to distribute traffic and an Auto Scaling Group (ASG) to manage our EC2 instances automatically.

### The "Why"

**ALB:** This is the single, public-facing entry point to our website. It accepts all user requests and intelligently routes them to the healthy web servers in our private subnets. If a server fails, the ALB stops sending traffic to it, ensuring users don't see errors.

**ASG:** This is the manager. It ensures we always have the desired number of instances running. If we set the desired count to 2, it will always make sure two healthy instances are running. If one terminates for any reason, the ASG automatically launches a new one using our Launch Template to replace it. It also handles scaling—adding or removing instances based on load.

---

## Phase 5, Step 1: Create the Application Load Balancer (ALB)

### The "Why" of the Target Group

Before creating the ALB, we must first create a Target Group. A Target Group is simply a logical grouping of our EC2 instances. The ALB's job is to forward traffic to this group. The Target Group is also responsible for performing health checks on each instance to see if it's healthy enough to receive traffic.

### Your Task (Console):

#### 1. Create the Target Group

1. Navigate to the **EC2 Dashboard**. On the left pane, scroll down to "Load Balancing" and click **Target Groups**.

   ![image](./img/29.png)

2. Click **Create target group**.

   ![image](./img/30.png)

3. **Choose a target type:** Select **Instances**.

   ![image](./img/31.png)

4. **Basic configuration:**
   - **Target group name:** `DigitalBoost-WordPress-TG`
   - **Protocol:** HTTP, **Port:** 80. (Our ALB will talk to our instances over HTTP on port 80).
   - **VPC:** Select your `DigitalBoost-VPC`.
5. **Health checks:** This is how the ALB determines if a server is working.
   - **Health check protocol:** HTTP
   - **Health check path:** `/` (This means the health checker will request the homepage of our website).
6. Click **Next**. On the "Register targets" page, **do not register any targets**. The Auto Scaling Group will handle this automatically.
7. Click **Create target group**.

   ![image](./img/32.png)

   ![image](./img/33.png)

   ![image](./img/34.png)

> **DOCUMENTATION:** Find your new Target Group and copy its ARN (Amazon Resource Name). It will look long, like `arn:aws:elasticloadbalancing:...`. Save this to your documentation file.

#### 2. Create the Application Load Balancer

1. On the left pane, under "Load Balancing", click **Load Balancers**.
2. Click **Create Load Balancer**.
3. Find the "Application Load Balancer" box and click **Create**.
4. **Basic configuration:**
   - **Load balancer name:** `DigitalBoost-ALB`
   - **Scheme:** Internet-facing.
   - **IP address type:** IPv4.
5. **Network mapping:**
   - **VPC:** Select your `DigitalBoost-VPC`.
   - **Mappings:** You need to select the Availability Zones and the **public subnets** for the ALB. For each of your two AZs, select the corresponding public subnet from the dropdown. The ALB must live in public subnets to be accessible from the internet.
6. **Security groups:**
   - Remove the default security group.
   - Select your `DigitalBoost-ALB-SG`.
7. **Listeners and routing:** This tells the ALB what to do with incoming traffic.
   - The default listener should be **Protocol:** HTTP, **Port:** 80.
   - For the "Default action", click the dropdown and select your `DigitalBoost-WordPress-TG`. This means "any traffic coming in on port 80 should be forwarded to the instances in my target group."
8. Leave everything else as default and click **Create load balancer**. It will take a few minutes to provision.

   ![image](./img/35.png)

   ![image](./img/36.png)

   ![image](./img/37.png)
   
---

## Phase 5, Step 2: Create the Auto Scaling Group (ASG)

### The "Why"

This is the component that brings everything together: it uses our Launch Template to create instances, places them in our private subnets, and registers them with our ALB's Target Group.

### Your Task (Console):

1. On the left pane of the EC2 Dashboard, scroll to the bottom and click **Auto Scaling Groups**.
2. Click **Create Auto Scaling group**.
3. **Step 1: Choose launch template or configuration:**
   - **Auto Scaling group name:** `DigitalBoost-WordPress-ASG`
   - **Launch template:** Select your `DigitalBoost-WordPress-Template` from the dropdown. Ensure the version is "Latest".
   - Click **Next**.
4. **Step 2: Choose instance launch options:**
   - **Network (VPC):** Your `DigitalBoost-VPC` should already be selected.
   - **Availability Zones and subnets:** This is where you tell the ASG where to launch the EC2 instances. Select both of your **private subnets**.
   - Click **Next**.
5. **Step 3: Configure advanced options:**
   - **Load balancing:** Select "Attach to an existing load balancer target group".
   - Choose your `DigitalBoost-WordPress-TG` from the dropdown.
   - **Health checks:** Enable ELB health checks. This tells the ASG to use the load balancer's health status to determine if an instance is healthy. This is a crucial best practice.
   - Click **Next**.
6. **Step 4: Configure group size and scaling policies:**

   - **Group size:**
     - **Desired capacity:** 2 (Start with two instances for high availability).
     - **Minimum capacity:** 1 (If something goes wrong, don't scale below one).
     - **Maximum capacity:** 4 (To control costs, don't let it scale beyond four).
   - **Scaling policies:** Select "Target tracking scaling policy".
     - **Metric type:** Average CPU utilization.
     - **Target value:** 50. This means "if the average CPU across all my instances goes above 50%, add a new instance."
   - Click **Next** through the remaining steps (Add notifications, Add tags) and finally click **Create Auto Scaling group**.

7. Go to your EC2 "Instances" dashboard. You should now see two new instances being launched! This is your
