public with sharing class CustomRelatedListTableCtrl {
    @AuraEnabled(cacheable=true)
    public static List<SObject> getRecords(String sObjectApiName, String recordId, String fields, String relatedField, Integer limitRecords ) {
        String temp = 'Id,' + fields;
        
        // String query = 'SELECT ' + temp + ' FROM ' + sObjectApiName + ' WHERE ' + relatedField + ' = :recordId LIMIT ' + limitRecords;
        String query = 'SELECT ' + temp + ' FROM ' + sObjectApiName + ' WHERE ' + relatedField + ' = :recordId';
        List<SObject> relatedRecords = Database.query(query);
        // System.debug(relatedRecords);
        return relatedRecords;
    }
    
    // Define a wrapper class to hold field info
    class FieldInfo {
        @AuraEnabled public String label;
        @AuraEnabled public String apiName;
        @AuraEnabled public String type;
        
        public FieldInfo(String label, String apiName, String type) {
            this.label = label;
            this.apiName = apiName;
            this.type = type;
        }
    }
    
    /**
     * Returns metadata for specific fields of a given SObject
     * @param sObjectApiName - The API name of the SObject (e.g., 'Account')
     * @param fieldApiNames - Comma-separated list of field API names (e.g., 'Name,Industry,CreatedDate')
     * @return List of FieldInfo objects
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldInfo> getFieldInfo(String sObjectApiName, String fieldApiNames, Integer resultsNum) {
        List<FieldInfo> results = new List<FieldInfo>();
        System.debug('Fetching field info for object: ' + sObjectApiName + ' and fields: ' + fieldApiNames);
        
        if (String.isBlank(sObjectApiName) || String.isBlank(fieldApiNames)) {
            return results;
        }
        
        try {
            // Describe the SObject
            Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
            Schema.SObjectType sobjectType = globalDescribe.get(sObjectApiName);
            
            if (sobjectType == null) {
                throw new AuraHandledException('Invalid object API name: ' + sObjectApiName);
            }
            
            // Split field names by comma and trim spaces
            List<String> fieldList = new List<String>();
            for (String f : fieldApiNames.split(',')) {
                if (!String.isBlank(f)) {
                    fieldList.add(f.trim());
                }
            }
            
            // Loop through each requested field / relationship path
            for (String fieldPath : fieldList) {
                results.add(resolveFieldPath(sobjectType, fieldPath));
            }
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching field info: ' + e.getMessage());
        }
        
        return results;
    }
    
    // Helper: turn API-ish names into human labels, e.g.
    // "RecordType" -> "Record Type", "My_Lookup__r" -> "My Lookup"
    private static String humanizeName(String apiName) {
        if (String.isBlank(apiName)) {
            return '';
        }
        
        String s = apiName;
        
        // Strip custom suffixes
        if (s.endsWith('__r') || s.endsWith('__c')) {
            s = s.substring(0, s.length() - 3);
        }
        
        // Replace underscores with spaces
        s = s.replace('__', ' ');
        s = s.replace('_', ' ');
        
        // Insert spaces before capital letters in camel case
        String result = '';
        for (Integer i = 0; i < s.length(); i++) {
            String ch = s.substring(i, i + 1);
            Boolean isUpper = ch == ch.toUpperCase() && ch != ch.toLowerCase();
            
            if (i > 0) {
                String prev = s.substring(i - 1, i);
                Boolean prevIsSpace = (prev == ' ');
                Boolean prevIsUpper = prev == prev.toUpperCase() && prev != prev.toLowerCase();
                
                if (isUpper && !prevIsSpace && !prevIsUpper) {
                    result += ' ';
                }
            }
            result += ch;
        }
        
        return result.trim();
    }
    
    // Helper: merge labels while avoiding obvious duplication
    private static String mergeLabel(String existing, String nextPart) {
        if (String.isBlank(nextPart)) {
            return existing;
        }
        if (String.isBlank(existing)) {
            return nextPart;
        }
        
        String e = existing.toLowerCase();
        String n = nextPart.toLowerCase();
        
        // If the new part already includes the existing as a prefix, prefer the new
        // e.g. existing = "Account", next = "Account Name" -> "Account Name"
        if (n.startsWith(e + ' ')) {
            return nextPart;
        }
        
        // If existing already contains the new part as a whole word, don't append
        // e.g. existing = "Account Name", next = "Name"
        if (e.equals(n) || e.endsWith(' ' + n) || e.contains(' ' + n + ' ')) {
            return existing;
        }
        
        return existing + ' ' + nextPart;
    }
    
    private static FieldInfo resolveFieldPath(Schema.SObjectType baseType, String fieldPath) {
        if (String.isBlank(fieldPath)) {
            return new FieldInfo('Invalid Field', fieldPath, 'Unknown');
        }
        
        Schema.SObjectType currentType = baseType;
        List<String> parts = fieldPath.split('\\.');
        String label = '';
        Schema.DescribeFieldResult finalFieldDesc;
        
        for (Integer i = 0; i < parts.size(); i++) {
            String part = parts[i].trim();
            
            if (String.isBlank(part)) {
                return new FieldInfo('Invalid Field', fieldPath, 'Unknown');
            }
            
            Map<String, Schema.SObjectField> fieldMap = currentType.getDescribe().fields.getMap();
            
            // Last segment: actual field on currentType
            if (i == parts.size() - 1) {
                if (!fieldMap.containsKey(part)) {
                    return new FieldInfo('Invalid Field', fieldPath, 'Unknown');
                }
                
                Schema.SObjectField fieldRef = fieldMap.get(part);
                finalFieldDesc = fieldRef.getDescribe();
                
                // Special case: if this is "Name" in a relationship path, just use "Name"
                String terminalLabel;
                if (part.equalsIgnoreCase('Name') && parts.size() > 1) {
                    terminalLabel = 'Name';
                } else {
                    terminalLabel = finalFieldDesc.getLabel();
                }
                
                label = mergeLabel(label, terminalLabel);
                
            } else {
                // Intermediate segment: relationship name
                Schema.SObjectField relField;
                Schema.DescribeFieldResult relDesc;
                relField = null;
                
                for (Schema.SObjectField f : fieldMap.values()) {
                    Schema.DescribeFieldResult d = f.getDescribe();
                    String relName = d.getRelationshipName();
                    
                    if (relName != null && relName.equalsIgnoreCase(part)) {
                        relField = f;
                        relDesc = d;
                        
                        // Follow the first referenced SObjectType
                        List<Schema.SObjectType> refTypes = relDesc.getReferenceTo();
                        if (refTypes == null || refTypes.isEmpty()) {
                            return new FieldInfo('Invalid Relationship', fieldPath, 'Unknown');
                        }
                        currentType = refTypes[0];
                        
                        // Use a humanized version of the relationship API name
                        String segmentLabel = humanizeName(part);
                        label = mergeLabel(label, segmentLabel);
                        
                        break;
                    }
                }
                
                if (relField == null) {
                    return new FieldInfo('Invalid Relationship', fieldPath, 'Unknown');
                }
            }
        }
        
        return new FieldInfo(
            label,
            fieldPath,
            (finalFieldDesc == null) ? 'Unknown' : String.valueOf(finalFieldDesc.getType())
        );
    }
}