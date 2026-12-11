#!/usr/bin/env bash
cd '/e/AI接单/Clawhunt/delivery/work/3125/repo-r15' || exit 9
echo '== A LTAI/acs/AliyunAccessKey/oss-cn =='
git grep -n -E 'LTAI|acs:|AliyunAccessKey|oss-cn-' -- ':!docs/checks/repo-hygiene.log'; echo "exit=$?"
echo '== B credential assignment with value =='
git grep -nE '(access_key|secret_key)[[:space:]]*=[[:space:]]*"[^"$]{6,}"'; echo "exit=$?"
echo '== C tfvars tracked =='
git ls-files | grep -i tfvars
echo '== D .example files =='
git ls-files | grep -E '[.]example$'
echo '== E hcl tracked =='
git ls-files | grep -Ei '[.]hcl$'
echo '== F backend/run artifacts ever committed =='
git rev-list --all --objects | grep -E 'backend[.]hcl|backend-mock|state-lock/[.]run|terraform[.]tfvars|plan[.]out|terraform[.]tfstate' ; echo "exit=$?"
echo '== G terraformrc =='
sed -n '1,40p' docs/terraformrc.mirror.example
echo '== H docker-compose =='
cat docker-compose.yml
echo END
