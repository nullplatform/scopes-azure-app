# The Azure mock rejects a Web App with user-assigned identities (it reads
# userAssignedIdentities as a map of strings). The integration tests still
# create, hand over and remove the application identity; attaching it to the
# app and to the slot is covered by deployment/modules/app_service.tftest.hcl.
locals {
  user_assigned_identity_ids = []
}
