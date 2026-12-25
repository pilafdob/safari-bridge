# Builds an unsigned shortcut that asks Safari to create an empty "Claude" tab group.
import plistlib,sys,uuid
act={'WFWorkflowActionIdentifier':'com.apple.mobilesafari.CreateNewTabGroup','WFWorkflowActionParameters':{
 'UUID':str(uuid.uuid4()).upper(),'name':'Claude','ShowWhenRun':False,
 'AppIntentDescriptor':{'TeamIdentifier':'0000000000','BundleIdentifier':'com.apple.mobilesafari','Name':'Safari','AppIntentIdentifier':'CreateNewTabGroup'}}}
plistlib.dump({'WFWorkflowActions':[act],'WFWorkflowClientVersion':'4018.0.4','WFWorkflowMinimumClientVersion':900,'WFWorkflowMinimumClientVersionString':'900',
 'WFWorkflowIcon':{'WFWorkflowIconStartColor':431817727,'WFWorkflowIconGlyphNumber':59511},'WFWorkflowImportQuestions':[],'WFWorkflowInputContentItemClasses':[],
 'WFWorkflowTypes':[],'WFWorkflowOutputContentItemClasses':[]},open(sys.argv[1],'wb'),fmt=plistlib.FMT_BINARY)
