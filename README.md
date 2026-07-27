# In vitro calcium analysis
Basic tool for analyzing in vitro calcium fluorescence data

This program was developed with the help of Claude AI to analyze calcium fluorescence in rodent brain slices.  It performs basic time-series ROI analysis for individual files, as well as the option to compare several files taken at different time points.  ROIs are analyzed and plotted as deltaF/F0 and data can be exported to Excel or as image files for later use.

## Main tab

The user begins by selecting a root directory and the desired .TIF file (typically a 'stack' consisting of multiple frames collected at set intervals by MicroManager or some other program). 
The user may choose to exclude some of the initial frames and perform simple smoothing to improve image quality.  After setting these options, hit the Load & Process button and the file will load in the main tab. Here I have excluded the first 10 frames (due to the rapid decrease in fluorescence that occurs in the first few seconds when the camera shutter is opened). Frames can be played back or scrolled through if desired.  NOTE: the program will attempt to read the frames per second from the file, but if it can't find the info it will revert to 5 fps on the playback. 

<img width="1287" height="1070" alt="image" src="https://github.com/user-attachments/assets/9af3a299-a2c5-4a35-955b-e7743dc2d145" />

## Photobleach Correction tab

After the file has loaded, the photobleach correction tab allows for an inspection of the applied correction.  Note that the only option available currently is a simple exponential photobleach, which is generally the sufficient for short files where this is the most common type of bleaching observed. 

<img width="1295" height="1078" alt="image" src="https://github.com/user-attachments/assets/c704cd19-b4b4-4484-9978-2615b5e686de" />

## ROI Selector tab

This is the main element of the analysis, where the user selects one of more ROIs for time series analysis. 
#### (1) Begin by choosing polygon, circle, or freehand tool to draw the ROI (s)
#### (2) Select 'ADD ROI' and draw over the desired region. Once the ROI has been added, it will populate (ROI 1) in the table. 
#### (3) Select 'ADD ROI' again and draw the next ROI.  Repeat until all desired ROIs are added.
#### (4) Select 'Save ROIs' to perform the analysis on the existing ROIs on this file.  The results will be displayed in the deltaF/F0 tab.
#### (5) If you want to save the ROIs for overlay onto a subsequent file (or multiple files), then select the 'SAVE ROI SET' button, and they will be written to a .mat file.
#### (6) LOAD ROI SET can be used to load a previous set of saved ROIs.  

<img width="1291" height="1077" alt="image" src="https://github.com/user-attachments/assets/4e4bc7a7-16ba-4467-96f6-cf7f8653609a" />

## deltaF/F0 tab

The selected ROIs will now appear as deltaF/F0 values.  Note that the # of baseline frames can be set by the user to allow for a longer or shorter baseline if desired.  The default here is the first ten frames. The ROIs can be written to an Excel file by clicking the 'Save to Excel' button for plotting elsewhere.   

<img width="1296" height="1067" alt="image" src="https://github.com/user-attachments/assets/7d042f2a-8a68-4739-a8a9-5347b4052368" />


In addition, two summary figure options are available. 


Click 'Create Summary Figure' to create a simple composite .PNG file with the image, ROIs, and deltaF/F) traces:

<img width="1365" height="666" alt="image" src="https://github.com/user-attachments/assets/609f9411-fb12-4e2d-a3ba-c4ae833401c9" />


You can also create 'stacked' delta F/F0 plots by clicking on the 'Create Stacked Traces' figure: 

<img width="967" height="643" alt="image" src="https://github.com/user-attachments/assets/66929038-165b-4be3-a40a-a6ba89b0304d" />


## Multi File Comparison tab

The last tab is useful for comparing two or more files from the same region, taken over several minutes (for example, prior to and during a drug application, washout, etc).
To use this option, the user begins by loading the baseline (control) file and selecting the ROIs as in the previous step.  Then, on the Multi File Comparison tab, add a condition label (Baseline), and select 'Add condition file' and re-select the same file.  This will set the average deltaF/F0 for the ROIs that will be used as a baseline for comparison to the other slices.
Add the next condition label (for example, Drug A), and select the condition file for that drug.  Do the same for additional drugs or washout.  


<img width="1290" height="1077" alt="image" src="https://github.com/user-attachments/assets/5de088db-f6e1-4a70-8f3c-bff92af7c016" />

The Save Comparison to Excel button is used to save the data.  The user can also click the 'Show Max Projections' button to display and save a .PNG of the files in order to confirm that the ROIs overlap properly and that the fields have not drifted too much over time. At this point, only X-Y shifts are accounted for across images when the 'Enable Registration' box is selected.  Future versions may be developed to correct for other forms of drift.  Any applied corrections are recorded in the Excel workbook.

<img width="1057" height="312" alt="image" src="https://github.com/user-attachments/assets/c842e214-4d1c-45da-9722-df6d75802936" />



