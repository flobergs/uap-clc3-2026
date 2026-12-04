RG=rg-clc3-root; APP=func-3q7pt7isvmshg
UPLOAD_TOKEN=$(az functionapp config appsettings list --name $APP --resource-group $RG --query "[?name=='UPLOAD_TOKEN'].value | [0]" -o tsv)
curl -H "X-Upload-Token: $UPLOAD_TOKEN" -F "file=@test.jpeg" https://$APP.azurewebsites.net/api/upload
# expect HTTP 200 + JSON {blobName, container, size, message}  (the first call after idle can take ~10–20 s: Flex cold start)
curl -H "X-Upload-Token: wrong-token" -F "file=@test.jpeg" https://$APP.azurewebsites.net/api/upload
# expect HTTP 401  (deliberate error for step 3)
