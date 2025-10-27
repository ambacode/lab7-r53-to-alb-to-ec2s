Project Title:
Terraform AWS Load-Balanced Web App Lab

Description:
A Terraform project to deploy a highly-available, load-balanced web application on AWS using a custom domain.

Architecture Diagram: Included in project folder.

Features:
VPC, Subnets, and Internet Gateway
2 EC2 Instances (Web Servers)
Application Load Balancer (ALB)
Route 53 records for root and www

Prerequisites:
Terminal environment (I'm using WSL for Linux in Windows 11)
Terraform installed whereever your terminal is running. In my case, installed in Linux.
AWS CLI installed and set up to link to your account with appropriate permissions. In my case, also in Linux.

Note 1: This deployment creates a new VPC, subnets, route table, and internet gateway; all in the us-east-1 region.
Note 2: You could automate more of this with access to the domain registrar's APIs but I don't have this access so some parts are manual as a result.

Steps to Deploy (in 3 Phases):

Phase 1: Domain Purchase & Local Setup

This phase involves the initial one-time purchase of your domain and preparing your local machine for the Terraform deployment.

Purchase Your Domain: Go to a paid domain registrar (like Namecheap) and purchase your domain, for example, abc123.com. You can also use a free domain but I used one I bought; so if you go that route some steps might be slightly different.

Save Terraform Files from git repo into a project folder.

Update terraform.tfvars with your domain's info.

________________________________________________

Phase 2: Automated AWS Deployment

This is the main automated step. We run a set of commands to build the entire infrastructure on AWS, including the DNS zone that will manage your domain.

Open Your Terminal: Launch a terminal or command prompt and navigate into the project folder you created previously.

Initialize Terraform: Run the command terraform init. This prepares your folder with terraform and downloads the necessary AWS provider plugin.

Run terraform apply:
Terraform will first show you a plan of all the resources it will create (EC2 instances, Load Balancer, Security Groups, Route 53 Hosted Zone, etc.).
It will ask for confirmation. Type yes and press Enter.

Copy the Name Server Output: After a few minutes, Terraform will finish creating everything. As its final step, it will print the name_servers output to your screen. Copy all four of these server addresses. They are the AWS name servers that are now assigned to your domain's hosted zone.

You should also test that the AWS environment is successfully deployed by browsing to your ALB's DNS name in a browser using the terraform output alb_dns_name. Make sure this works before continuing!

Pro tip: If you ever needed to edit one resource (for instance the user data for the EC2 instances) you can use terraform's replace command, which can be better than having to SSH in or do a full destroy/apply.
For example:
1. update the user data however you want/need
2. terraform apply -replace=aws_instance.web_server

________________________________________________

Phase 3: Manual DNS Delegation on your domain name host

This is the final, one-time manual step where you tell the domain name host to delegate control of your domain's DNS to the AWS Route53 name servers you just copied.

Log in to your account on the domain name service's site.
Navigate to your "Domain List" and find and click something like a "Manage" button next to yourdomain.com.
Find the "NAMESERVERS" section.
Set to Custom DNS.
Paste the four AWS name server addresses from your terminal output into the fields provided. Then, save your changes.

After you save, it may take anywhere from a few minutes to 48 hours for the changes to propagate across the internet. Once it does, your domain will be fully connected, and www.yourdomain.com will point to your AWS servers.

Note: Use an incognito browser to test that the ALB is directing traffic to both servers. By default, it will direct all traffic from the same end device to the same server (using cookies) so incognito gets around that. Alternatively you can turn off session stickiness by editing the alb target group in main.tf... however with it enabled we can test that both sticky sessions AND load balancing are working! :)

Yes, it's quite a wait --- but now you have successfully deployed an AWS-hosted load-balanced website with DNS servers that are propagated across the world! Congrats!
