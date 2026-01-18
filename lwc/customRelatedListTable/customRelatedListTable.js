import { LightningElement, api, wire, track } from 'lwc';
import getRecords from '@salesforce/apex/CustomRelatedListTableCtrl.getRecords';
import getFieldInfo from '@salesforce/apex/CustomRelatedListTableCtrl.getFieldInfo';
import { NavigationMixin } from "lightning/navigation";

import { fetchFromObject } from "c/utils"

export default class CustomRelatedListTable extends NavigationMixin(LightningElement) {
    @api recordId;
    @api objectApiNameCmp;
    @api title;
    @api iconName;
    @api fieldsInput;
    @api relatedField;
    @api limit;
    @api childRelationshipName;
    @api
    set sortField(value) {
        this.sortedBy = value;
    };

    get sortField() {
        return this.sortedBy;
    }

    @api
    set sortOrder(value) {
        this.sortDirection = value == 'Ascending' ? 'asc' : 'desc';
    };

    get sortOrder() {
        return this.sortDirection;
    }

    columns = [];

    data = [];

    allData = [];

    sortDirection;
    sortedBy;

    resultsSize = 0;

    get fullTitle() {
        return this.title + ' (' + this.resultsSize + ')';
    }

    get showViewAllButton() {
        if (this.resultsSize > this.limit) return true;
    }

    handleSort(event) {
        const { fieldName: sortedByField, sortDirection } = event.detail;
        const cloneData = [...this.allData];

        cloneData.sort(this.sortBy(sortedByField, sortDirection === 'asc' ? 1 : -1));
        this.data = cloneData.slice(0, this.limit);
        this.sortDirection = sortDirection;
        this.sortedBy = sortedByField;
    }

    sortBy(field, reverse, primer) {
        const key = primer
            ? function (x) {
                return primer(x[field]);
            }
            : function (x) {
                return x[field];
            };

        return function (a, b) {
            a = key(a);
            b = key(b);
            return reverse * ((a > b) - (b > a));
        };
    }

    @wire(getFieldInfo, { sObjectApiName: "$objectApiNameCmp", fieldApiNames: "$fieldsInput", resultsNum: "$limit" })
    wiredFunnction({ data, error }) {
        if (data) {
            console.log(data);
            this.columns = data.map(field => {

                let returnable = {}
                returnable.label = field.label;
                returnable.fieldName = field.apiName;
                returnable.sortable = true;
                returnable.type = 'text';
                if (field.type == 'DATETIME') {
                    returnable.type = 'date';
                    returnable.typeAttributes = {
                        year: "2-digit",
                        month: "2-digit",
                        day: "2-digit",
                        hour: "2-digit",
                        minute: "2-digit"
                    }
                    if (field.type == 'DATE') returnable.type = 'date-local';
                }
                return returnable;
            })
            this.columns[0] =
                { label: this.columns[0].label, fieldName: 'url', type: 'url', typeAttributes: { label: { fieldName: this.columns[0].label }, target: '_self' } };
            getRecords({
                sObjectApiName: this.objectApiNameCmp,
                recordId: this.recordId,
                fields: this.fieldsInput,
                relatedField: this.relatedField,
                limitRecords: this.limit.CustomRelatedListTable
            })
                .then(result => {
                    this.resultsSize = result.length;
                    this.allData = result.map(item => { return { ...item, url: '/lightning/r/' + item.Id + '/view' } });

                    const dataList = [];
                    const myFields = [...this.columns, { fieldName: this.fieldsInput.split(',')[0] }]
                    for (let i of this.allData) {
                        let newObj = {};
                        for (let c of myFields) {
                            newObj[c.fieldName] = fetchFromObject(i, c.fieldName);
                        }
                        dataList.push(newObj);
                    }
                    this.allData = [...dataList];

                    const cloneData = [...this.allData];
                    cloneData.sort(this.sortBy(this.sortedBy, this.sortDirection === 'asc' ? 1 : -1));
                    this.data = cloneData.slice(0, this.limit);
                })
                .catch(error => {
                    console.error('Error fetching records:', error);
                });

        }
    }

    navigateToRelatedList(event) {
        event.preventDefault();
        event.stopPropagation();
        this[NavigationMixin.Navigate]({
            type: "standard__recordRelationshipPage",
            attributes: {
                recordId: this.recordId,
                objectApiName: "Account",
                relationshipApiName: this.childRelationshipName,
                actionName: "view",
            },
        });
    }
}