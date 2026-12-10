# Remote state for this environment: OSS bucket + Table Store lock table.
#
# The four names below are the values printed by bootstrap/ for this environment.
# When the account uses different names, edit these values and re-run make init;
# they are the only account-specific strings in the environment directory.
terraform {
  backend "oss" {
    bucket = "msp-tfstate-test"
    key    = "envs/test/terraform.tfstate"
    region = "cn-shanghai"

    tablestore_endpoint = "https://msp-tfstate-test.cn-shanghai.ots.aliyuncs.com"
    tablestore_table    = "tfstate_lock_test"
  }
}
