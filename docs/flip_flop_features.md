# Flip Flop Features
We utilize the [flipflop gem](https://github.com/voormedia/flipflop) to allow portions of the system to be turned on and off in real time.  
Specifically maintenance mode and when we do feature development

## Features in the UI
  **Note** You must have administration privileges to connect to the features in the UI

  The gem has [documentation on the ui](https://github.com/voormedia/flipflop)
  
* http://localhost:3000/features
* https://tigerdata-qa.princeton.edu/features
* https://tigerdata-staging.princeton.edu/features
* https://tigerdata-prod.princeton.edu/features

## Features from the command line
Any person who can ssh onto the servers may flip a feature from the command line utilizing the built in rake tasks the FlipFlop gem provides
Run `rake flipflop:turn_on\[<feature name>,active_record]`.  For example to put the system into planned maintenance mode:
```
rake flipflop:turn_on\[planned_maintenance,active_record]
```

Run `rake flipflop:turn_off\[<feature name>,active_record]`.  For example to take the system out of planned maintenance mode:
```
rake flipflop:turn_off\[planned_maintenance,active_record]
```

Available features can be found in the codebase in config/features.yml
